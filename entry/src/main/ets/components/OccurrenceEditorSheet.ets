/**
 * OccurrenceEditorSheet — 单次课编辑底部弹层, 对齐 Android
 * ui/screen/edit/OccurrenceEditor.kt (268L) + OccurrenceSaveDialogs.kt 的
 * 删除确认/冲突确认两个决策点。
 *
 * 入口: 课表点课 → CourseDetailSheet「改这一次」→ SchedulePage resolve 出
 * CourseOccurrence 后挂载本弹层 (挂载即 aboutToAppear 初始化, 关闭即卸载,
 * 与 Android key(occurrence) 重挂语义一致)。
 *
 * 保存管线 (对齐 OccurrenceEditor.save + Android ScheduleRepository.saveOccurrence):
 *   快照 → 校验 (日期/节次/自定义时间) → atDate 生成替换单周行 → without 拆原行
 *   → 冲突明细确认 → 删原行 + 写 remaining/replacement → 组内 mergeMatchingRows。
 * 鸿蒙端 ScheduleRepository 无 saveOccurrence 事务, 由本文件用既有
 * updateCourse/insertCourse/deleteCourse 原语组合 (差异见任务报告)。
 *
 * 平台差异 (Android 有、鸿蒙端没有):
 *   - 原生 RangeSlider: ArkUI SDK 无双头滑杆 (grep SDK 仅 slider.d.ts 单头),
 *     节次区间退化为 NumberStepper 对 (起始节次/连续节数)。
 */
import { BusinessError } from '@kit.BasicServicesKit';
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { ScheduleRepository } from '../model/ScheduleRepository';
import {
  CourseOccurrence, CourseOccurrences, copyCourse, entitiesEqual, maxStandardNode
} from '../model/CourseOccurrence';
import { effectiveCourseTime, parseTimeSlotRows } from '../utils/TimeTableUtils';
import { semesterStatus, SemesterStatus } from '../utils/DateUtils';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { getHolidayTransfers } from '../utils/AppPrefs';
import { OccurrenceSaveDialogs } from '../utils/OccurrenceSaveDialogs';
import { colors, SleepyTypography } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';

/** 无效 HH:mm 判定 (手工解析, 禁 regex)。 */
function isValidHm(value: string): boolean {
  const parts: string[] = value.trim().split(':');
  if (parts.length !== 2 || parts[0].length === 0 || parts[1].length !== 2) {
    return false;
  }
  const h: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  return !Number.isNaN(h) && !Number.isNaN(m) && h >= 0 && h <= 23 && m >= 0 && m <= 59;
}

/** [n, n+count-1] 每个节点都存在于作息表 (对齐 Kotlin rows.any/all 检查)。 */
function allNodesPresent(rows: TimeSlotRow[], n: number, count: number): boolean {
  for (let v: number = n; v < n + count; v++) {
    let found: boolean = false;
    for (const r of rows) {
      if (r.node === v) {
        found = true;
        break;
      }
    }
    if (!found) {
      return false;
    }
  }
  return true;
}

/** 错误信息提取 (BusinessError / Error 兜底)。 */
function errMsg(e: Object): string {
  const be = e as BusinessError;
  if (be !== null && be !== undefined && typeof be.message === 'string' && be.message.length > 0) {
    return be.message;
  }
  const ie = e as Error;
  return ie.message !== undefined ? ie.message : String(e);
}

@Component
export struct OccurrenceEditorSheet {
  /** 待编辑的单次课 (null = 不挂载) */
  @Prop occurrence: CourseOccurrence | null = null;
  /** 所属课表 */
  @Prop table: TimeTableEntity | null = null;
  /** 是否显示 */
  @Prop visible: boolean = false;
  @Prop isDark: boolean = false;
  /** 打开即表单态 (入口已表达调整意图) — 对齐 Android startInEdit */
  @Prop startInEdit: boolean = false;
  /** 数据仓 (调用方注入, 不响应式) */
  repo: ScheduleRepository | null = null;
  onDismiss?: () => void;

  // ── 表单状态 (对齐 OccurrenceEditor.kt:47-71) ──
  @State editing: boolean = false;
  @State busy: boolean = false;
  @State error: string = '';
  @State date: string = '';
  @State node: string = '';
  @State step: string = '';
  @State room: string = '';
  @State custom: boolean = false;
  @State start: string = '08:00';
  @State end: string = '09:40';
  // ── 决策弹层状态 (对齐 OccurrenceSaveDialogs.ask 的两处挂起点) ──
  @State showDeleteConfirm: boolean = false;
  @State showConflictConfirm: boolean = false;
  @State conflictLines: string[] = [];
  /** 双头滑杆本地显示值: 起点/终点均在 1..maxStandardNode */
  @State nodeSliderStart: number = 1;
  @State nodeSliderEnd: number = 1;
  /** 打开弹层时的原始区间, 用于恢复 Android 幽灵基线 */
  private ghostBaseline: [number, number] = [1, 1];
  private maxStandard: number = 1;
  /** 冲突确认挂起期间暂存的替换单周行 */
  private stagedReplacement: CourseEntity | null = null;

  aboutToAppear(): void {
    this.resetForm();
  }

  /** 按打开时刻的 occurrence 重算表单初值 (对齐 remember 初始块)。 */
  private resetForm(): void {
    const occ: CourseOccurrence | null = this.occurrence;
    const table: TimeTableEntity | null = this.table;
    if (occ === null || table === null) {
      return;
    }
    const course: CourseEntity = occ.course;
    this.editing = this.startInEdit;
    this.busy = false;
    this.error = '';
    this.date = occ.displayDate;
    this.node = String(course.startNode);
    this.step = String(course.step);
    // 单次调课地点: 只改这一次的教室, 其余周次保持原地点。
    this.room = course.room;
    this.custom = course.ownTime || course.isIrregularTime;
    const range: [string, string] | null = effectiveCourseTime(
      this.custom, course.startTime, course.endTime, course.startNode, course.step, table.timeJson);
    this.start = range !== null ? range[0] : '08:00';
    this.end = range !== null ? range[1] : '09:40';
    this.showDeleteConfirm = false;
    this.showConflictConfirm = false;
    this.conflictLines = [];
    const maxStandard: number = maxStandardNode(table.timeJson);
    this.maxStandard = maxStandard;
    this.ghostBaseline = [course.startNode, course.step];
    this.nodeSliderStart = Math.max(1, Math.min(course.startNode, maxStandard));
    this.nodeSliderEnd = Math.max(
      this.nodeSliderStart,
      Math.min(course.startNode + course.step - 1, maxStandard)
    );
    this.stagedReplacement = null;
  }

  /** 标准域滑杆摘要, 复用 Android slot_summary_period_* 文案。 */
  private nodeSliderSummary(): string {
    const start: number = this.nodeSliderStart;
    const end: number = this.nodeSliderEnd;
    const count: number = end - start + 1;
    if (count <= 1) {
      return getContext(this).resourceManager.getStringByNameSync('slot_summary_period_single', start);
    }
    return getContext(this).resourceManager.getStringByNameSync(
      'slot_summary_period_range', start, end, count
    );
  }

  /** 滑杆回调统一先写 node/step 原值, 再夹取驱动摘要显示。 */
  private applyNodeSlider(start: number, end: number): void {
    const boundedStart: number = Math.max(1, Math.min(Math.round(start), this.maxStandard));
    const boundedEnd: number = Math.max(
      boundedStart,
      Math.min(Math.round(end), this.maxStandard)
    );
    this.node = String(boundedStart);
    this.step = String(boundedEnd - boundedStart + 1);
    this.nodeSliderStart = boundedStart;
    this.nodeSliderEnd = boundedEnd;
  }

  hide(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  private close(): void {
    this.hide();
  }

  /** 标准域 (1..maxStd 连续标准节次且本卡非非常规槽位) — 对齐 standardRange。 */
  private standardRange(course: CourseEntity, maxStd: number): boolean {
    return course.startNode >= 1 && course.startNode <= maxStd && !course.isIrregularNode;
  }

  // ═══════════════════════════════════════════════════════════
  //  保存/删除管线 (对齐 OccurrenceEditor.save)
  // ═══════════════════════════════════════════════════════════

  /** 「删除本次」入口 → 删除确认弹层 */
  requestDelete(): void {
    if (this.busy) {
      return;
    }
    this.showDeleteConfirm = true;
  }

  /** 删除确认通过 → 落库 (replacement=null, 对齐 Android deleteConfirmed) */
  async confirmDelete(): Promise<void> {
    this.showDeleteConfirm = false;
    const occ: CourseOccurrence | null = this.occurrence;
    const table: TimeTableEntity | null = this.table;
    if (occ === null || table === null || this.repo === null || this.busy) {
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      // 删除同样受映射未变守卫 — 对齐 Android OccurrenceEditor.save(delete=true) 的
      // :81-83 前置校验 (映射变了 → 原单次已不在该日期, 拒绝保存)。
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(getContext(this), table.id);
      const mappedDelete: string | null = HolidayTransferOps.courseDateForDate(occ.displayDate, transfers);
      if (occ.course.fixedDate === null && mappedDelete !== occ.sourceDate) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_transfer_changed'));
        return;
      }
      const saved: boolean = await this.writeOccurrence(occ, null, table);
      if (saved) {
        this.close();
      } else {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_stale'));
      }
    } catch (e) {
      const msg: string = errMsg(e as Object);
      this.error = msg.length > 0 ? msg : getContext(this).resourceManager.getStringSync($r('app.string.cmp_delete_failed_retry'));
    } finally {
      this.busy = false;
    }
  }

  /** 「保存本次」入口 → 校验 + 冲突确认 (无冲突直接落库) */
  async requestSave(): Promise<void> {
    if (this.busy) {
      return;
    }
    const occ: CourseOccurrence | null = this.occurrence;
    const table: TimeTableEntity | null = this.table;
    const repo: ScheduleRepository | null = this.repo;
    if (occ === null || table === null || repo === null) {
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      const course: CourseEntity = occ.course;
      const snapshot: CourseEntity[] = await repo.getCourses(table.id);
      // 调休映射读取 + 未变守卫 — 对齐 Android OccurrenceEditor.save (:81-83):
      // 打开期间映射被改 → 原单次课已不在该日期, 拒绝保存 (occurrence_transfer_changed)。
      const transfers: HolidayTransferEntry[] = getHolidayTransfers(getContext(this), table.id);
      const mapped: string | null = HolidayTransferOps.courseDateForDate(occ.displayDate, transfers);
      if (course.fixedDate === null && mapped !== occ.sourceDate) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_transfer_changed'));
        return;
      }
      // 目标日期: 与展示日相同或落在学期范围内
      const target: string = this.date;
      const targetIn: boolean = semesterStatus(table.startDate, table.maxWeek,
        new Date(Number(target.substring(0, 4)), Number(target.substring(5, 7)) - 1, Number(target.substring(8, 10)))) === SemesterStatus.IN_RANGE;
      if (target !== occ.displayDate && !targetIn) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.cmp_date_out_of_semester'));
        return;
      }
      const n: number = Number(this.node);
      const count: number = Number(this.step);
      const rows: TimeSlotRow[] = parseTimeSlotRows(table.timeJson);
      const nodeExists: boolean = rows.some((r: TimeSlotRow): boolean => r.node === n);
      const allNodesExist: boolean = allNodesPresent(rows, n, count);
      if (!Number.isInteger(n) || !nodeExists || !Number.isInteger(count)
        || count <= 0 || count > rows.length || n + count > 2147483647 || !allNodesExist) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_invalid_nodes'));
        return;
      }
      let startValue: string = '';
      let endValue: string = '';
      if (this.custom) {
        startValue = this.start.trim();
        endValue = this.end.trim();
        const sOk: boolean = isValidHm(startValue);
        const eOk: boolean = isValidHm(endValue);
        const sMin: number = sOk ? Number(startValue.substring(0, 2)) * 60 + Number(startValue.substring(3, 5)) : 0;
        const eMin: number = eOk ? Number(endValue.substring(0, 2)) * 60 + Number(endValue.substring(3, 5)) : 0;
        if (!sOk || !eOk || eMin <= sMin) {
          this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_invalid_time'));
          return;
        }
      }
      // 库里 room 可能带首尾空白: 未改动时逐字保留, 防止"一个字段没改"的保存
      // 也把课程行永久拆碎 (对齐 Android savedRoom 注释)。
      const savedRoom: string = this.room === course.room ? course.room : this.room.trim();
      const edited: CourseEntity = copyCourse(course);
      edited.startNode = n;
      edited.step = count;
      edited.ownTime = this.custom;
      edited.isIrregularTime = this.custom;
      // Android OccurrenceEditor.kt:108: 按目标节点 edgeClass 重算该标志
      const tableRows: TimeSlotRow[] = parseTimeSlotRows(table.timeJson);
      edited.isIrregularNode = tableRows.some(
        (r: TimeSlotRow): boolean => r.node === n && r.edgeClass !== '');
      edited.startTime = this.custom ? startValue : '';
      edited.endTime = this.custom ? endValue : '';
      edited.room = savedRoom;
      const normalized: CourseEntity = edited.normalizeNode(table.timeJson);
      // A time-only edit retains the occurrence's provenance without asking to choose it again.
      let replacement: CourseEntity;
      if (target === occ.displayDate) {
        replacement = CourseOccurrences.atDate(normalized, occ.sourceDate, table, course.fixedDate !== null);
      } else {
        // 跨日保存走调休询问链 — 对齐 Android OccurrenceEditor.save (:115):
        // destinations 返回 null = 用户取消 (保存中止, 不落库)。
        const chosen: CourseEntity[] | null = await OccurrenceSaveDialogs.destinations(
          getContext(this), [CourseOccurrences.atDate(normalized, target, table, false)], table, transfers);
        if (chosen === null || chosen.length === 0) {
          return;
        }
        replacement = chosen[0];
      }
      const remaining: CourseEntity[] = CourseOccurrences.without(course, occ.sourceDate, table.startDate);
      const base: CourseEntity[] = snapshot.filter((c: CourseEntity): boolean => c.id !== course.id);
      const withRemaining: CourseEntity[] = base.concat(remaining);
      const details: string[] = CourseOccurrences.conflictDetails([replacement], withRemaining, table, transfers);
      if (details.length > 0) {
        this.stagedReplacement = replacement;
        this.conflictLines = details.slice(0, 6);
        this.showConflictConfirm = true;
        return;
      }
      const saved: boolean = await this.writeOccurrence(occ, replacement, table);
      if (saved) {
        this.close();
      } else {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_stale'));
      }
    } catch (e) {
      const msg: string = errMsg(e as Object);
      this.error = msg.length > 0 ? msg : getContext(this).resourceManager.getStringSync($r('app.string.occurrence_save_failed'));
    } finally {
      this.busy = false;
    }
  }

  /** 冲突确认「仍然保存」→ 落库 */
  async confirmConflictSave(): Promise<void> {
    this.showConflictConfirm = false;
    const occ: CourseOccurrence | null = this.occurrence;
    const table: TimeTableEntity | null = this.table;
    if (occ === null || table === null) {
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      const replacement: CourseEntity | null = this.stagedReplacement;
      this.stagedReplacement = null;
      if (replacement === null) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_save_failed'));
        return;
      }
      const saved: boolean = await this.writeOccurrence(occ, replacement, table);
      if (saved) {
        this.close();
      } else {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_stale'));
      }
    } catch (e) {
      const msg: string = errMsg(e as Object);
      this.error = msg.length > 0 ? msg : getContext(this).resourceManager.getStringSync($r('app.string.occurrence_save_failed'));
    } finally {
      this.busy = false;
    }
  }

  /** 冲突确认「返回修改」 */
  cancelConflict(): void {
    this.showConflictConfirm = false;
    this.stagedReplacement = null;
  }

  /**
   * 落库 — 用仓库既有原语组合 Android saveOccurrence 的写路径
   * (期望快照校验 → without 拆行 → 写 remaining/replacement → 组内合并)。
   * 返回 false = 期望校验失败 (stale)。
   */
  private async writeOccurrence(occ: CourseOccurrence, replacement: CourseEntity | null,
    table: TimeTableEntity): Promise<boolean> {
    const repo: ScheduleRepository | null = this.repo;
    if (repo === null) {
      return false;
    }
    const course: CourseEntity = occ.course;
    // 乐观并发校验: 库里该行必须与打开弹层时的实体逐字相同。
    const current: CourseEntity | null = await repo.getCourse(course.id);
    if (current === null || !entitiesEqual(current, course)) {
      return false;
    }
    const remaining: CourseEntity[] = CourseOccurrences.without(course, occ.sourceDate, table.startDate);
    if (remaining.length === 0) {
      if (replacement === null) {
        await repo.deleteCourse(course.id);
      } else {
        const rep: CourseEntity = copyCourse(replacement);
        rep.id = course.id;
        rep.tableId = table.id;
        rep.groupId = course.groupId;
        await repo.updateCourse(rep);
      }
    } else {
      // 第一段保留原行 id → updateCourse 原位覆盖; 其余段/替换单周行 id=0 → 插入。
      await repo.updateCourse(remaining[0]);
      for (let i: number = 1; i < remaining.length; i++) {
        await repo.insertCourse(copyCourse(remaining[i]));
      }
      if (replacement !== null) {
        await repo.insertCourse(copyCourse(replacement));
      }
    }
    if (replacement !== null && course.groupId.trim().length > 0) {
      await this.mergeGroupRows(repo, table.id, course.groupId);
    }
    return true;
  }

  /** 组内同形行合并落库 (对齐 Android mergeMatchingCourseRows)。 */
  private async mergeGroupRows(repo: ScheduleRepository, tableId: number, groupId: string): Promise<void> {
    const original: CourseEntity[] = await repo.getGroupCourses(tableId, groupId);
    const merged: CourseEntity[] = CourseOccurrences.mergeMatchingRows(original);
    for (const row of original) {
      let found: CourseEntity | null = null;
      for (const m of merged) {
        if (m.id === row.id) {
          found = m;
          break;
        }
      }
      if (found === null) {
        await repo.deleteCourse(row.id);
      } else if (!entitiesEqual(row, found)) {
        await repo.updateCourse(found);
      }
    }
  }

  // ═══════════════════════════════════════════════════════════
  //  BUILD
  // ═══════════════════════════════════════════════════════════

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (!this.visible || this.occurrence === null || this.table === null) {
        Blank();
      } else {
        // 点击遮罩关闭 (busy 时忽略)
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#40000000')
          .onClick(() => {
            if (!this.busy) {
              this.hide();
            }
          });
        // 底部卡片 — Stack+Column 惯例 (对齐 ShareScheduleSheet/CourseDetailSheet)
        Column() {
          Scroll() {
            Column() {
              Text(this.occurrence !== null ? this.occurrence.course.courseName : '')
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .lineHeight(SleepyTypography.titleLarge.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis });
              Text(this.occurrence !== null
                ? `${this.occurrence.displayDate} · ${this.occurrence.course.nodeString()}` : '')
                .fontSize(13)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .margin({ top: 4 });
              if (!this.editing) {
                DialogActionButtons({
                  dismissText: getContext(this).resourceManager.getStringSync($r('app.string.occurrence_adjust')),
                  onDismiss: (): void => {
                    this.editing = true;
                  },
                  confirmText: getContext(this).resourceManager.getStringSync($r('app.string.occurrence_delete')),
                  onConfirm: (): void => {
                    this.requestDelete();
                  },
                  destructive: true,
                  confirmEnabled: !this.busy,
                  dismissEnabled: !this.busy,
                  isDark: this.isDark
                })
                  .width('100%')
                  .margin({ top: 16 });
              } else {
                // ── 上课日期 ──
                this.DateRow();
                // ── 节次 (标准域步进器 / 越界域文本框) ──
                this.NodeRow();
                // ── 自定义本次起止时间 ──
                Row() {
                  Toggle({ type: ToggleType.Checkbox, isOn: this.custom })
                    .onChange((on: boolean) => {
                      const occ: CourseOccurrence | null = this.occurrence;
                      const table2: TimeTableEntity | null = this.table;
                      if (on && occ !== null && table2 !== null) {
                        const course: CourseEntity = occ.course;
                        const n: number = Number.isInteger(Number(this.node)) && Number(this.node) > 0
                          ? Number(this.node) : course.startNode;
                        const c: number = Number.isInteger(Number(this.step)) && Number(this.step) > 0
                          ? Number(this.step) : course.step;
                        const range: [string, string] | null = effectiveCourseTime(
                          false, '', '', n, c, table2.timeJson);
                        if (range !== null) {
                          this.start = range[0];
                          this.end = range[1];
                        }
                      }
                      this.custom = on;
                    })
                    .width(24).height(24);
                  Text($r('app.string.occurrence_custom_time'))
                    .fontSize(14)
                    .fontColor(colors(this.isDark).onSurface)
                    .margin({ left: 8 });
                }
                .width('100%')
                .margin({ top: 12 });
                if (this.custom) {
                  Row({ space: 12 }) {
                    Column() {
                      Text($r('app.string.occurrence_start')).fontSize(11)
                        .fontColor(colors(this.isDark).onSurfaceVariant).margin({ bottom: 4 });
                      TextInput({ text: this.start, placeholder: 'HH:mm' })
                        .height(40).borderRadius(14)
                        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                        .onChange((v: string): void => {
                          this.start = v;
                        });
                    }
                    .layoutWeight(1)
                    Column() {
                      Text($r('app.string.occurrence_end')).fontSize(11)
                        .fontColor(colors(this.isDark).onSurfaceVariant).margin({ bottom: 4 });
                      TextInput({ text: this.end, placeholder: 'HH:mm' })
                        .height(40).borderRadius(14)
                        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                        .onChange((v: string): void => {
                          this.end = v;
                        });
                    }
                    .layoutWeight(1)
                  }
                  .width('100%')
                  .margin({ top: 8 });
                }
                // ── 地点/教室 ──
                Column() {
                  Text($r('app.string.course_room')).fontSize(11)
                    .fontColor(colors(this.isDark).onSurfaceVariant).margin({ bottom: 4 });
                  TextInput({ text: this.room, placeholder: $r('app.string.course_room') })
                    .height(40).borderRadius(14)
                    .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                    .onChange((v: string): void => {
                      this.room = v;
                    });
                }
                .width('100%')
                .margin({ top: 12 });
                Button(this.busy ? $r('app.string.occurrence_busy') : $r('app.string.occurrence_save'))
                  .width('100%')
                  .height(44)
                  .fontSize(15)
                  .fontColor(colors(this.isDark).onPrimary)
                  .backgroundColor(colors(this.isDark).primary)
                  .borderRadius(18)
                  .margin({ top: 16 })
                  .enabled(!this.busy)
                  .onClick(() => {
                    this.requestSave();
                  });
              }
              if (this.error.length > 0) {
                Text(this.error)
                  .fontSize(13)
                  .fontColor(colors(this.isDark).error)
                  .margin({ top: 10 });
              }
              Blank().height(16);
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: '70%' })
          .scrollBar(BarState.Off)
          .align(Alignment.Top);
        }
        .width('100%')
        .padding(20)
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 })
        .hitTestBehavior(HitTestMode.Block);
      }
      // ── 删除确认弹层 (对齐 dialogs.ask destructive) ──
      if (this.showDeleteConfirm && this.occurrence !== null) {
        this.QuestionDialog($r('app.string.occurrence_delete_title'),
          `${this.occurrence.course.courseName}\n${this.occurrence.displayDate} · ${this.occurrence.course.nodeString()}`,
          $r('app.string.occurrence_delete'), true);
      }
      // ── 冲突确认弹层 (对齐 confirmConflicts) ──
      if (this.showConflictConfirm) {
        this.ConflictDialog();
      }
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Bottom);
  }

  /** 上课日期行 — 点击弹原生日期选择器, 只收展示日原样或学期范围内日期。 */
  @Builder
  DateRow() {
    Column() {
      Text($r('app.string.occurrence_date')).fontSize(11)
        .fontColor(colors(this.isDark).onSurfaceVariant).margin({ bottom: 4 });
      Row() {
        Text(this.date).fontSize(16).fontColor(colors(this.isDark).onSurface);
        Blank();
        // Android: Icons.Outlined.CalendarMonth, 默认 24dp, tint=primary
        Image($r('app.media.ic_calendar_month'))
          .width(24).height(24)
          .fillColor(colors(this.isDark).primary)
          .accessibilityText($r('app.string.select_date'))
          .onClick(() => {
            this.openDatePicker();
          });
      }
      .width('100%')
      .padding(16)
      .borderRadius(14)
      .backgroundColor(colors(this.isDark).surfaceContainer);
    }
    .width('100%')
    .margin({ top: 4 })
    .onClick(() => {
      this.openDatePicker();
    });
  }

  private openDatePicker(): void {
    const occ: CourseOccurrence | null = this.occurrence;
    const table: TimeTableEntity | null = this.table;
    if (occ === null || table === null || this.busy) {
      return;
    }
    const parts: string[] = this.date.split('-');
    const initDate: Date = parts.length === 3
      ? new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
      : new Date();
    DatePickerDialog.show({
      start: new Date(2000, 0, 1),
      end: new Date(2100, 11, 31),
      selected: initDate,
      onAccept: (result: DatePickerResult) => {
        const now: Date = new Date();
        const y: number = result.year ?? now.getFullYear();
        const m0: number = result.month ?? now.getMonth();
        const d: number = result.day ?? now.getDate();
        const picked: string = `${y}-${String(m0 + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
        if (picked === occ.displayDate) {
          this.date = picked;
          return;
        }
        const candidate: Date = new Date(y, m0, d);
        if (semesterStatus(table.startDate, table.maxWeek, candidate) === SemesterStatus.IN_RANGE) {
          this.date = picked;
        } else {
          this.error = getContext(this).resourceManager.getStringSync($r('app.string.cmp_date_out_of_semester'));
        }
      }
    });
  }

  /** 节次行: 标准域 = 步进器对 (SDK 无 RangeSlider); 越界/非常规 = 文本框对。 */
  @Builder
  NodeRow() {
    Column() {
      if (this.occurrence === null || this.table === null) {
        Blank();
      } else {
        this.NodeRowInner(this.occurrence.course, maxStandardNode(this.table.timeJson));
      }
    }
    .width('100%')
    .margin({ top: 12 });
  }

  @Builder
  NodeRowInner(course: CourseEntity, maxStd: number) {
    if (this.standardRange(course, maxStd) && maxStd >= 1) {
      Column() {
        Text(this.nodeSliderSummary())
          .fontSize(SleepyTypography.bodyMedium.fontSize)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 4, bottom: 4 });
        Slider({
          value: this.nodeSliderStart,
          min: 1,
          max: maxStd,
          step: 1,
          style: SliderStyle.OutSet
        })
          .width('100%')
          .selectedColor(colors(this.isDark).primary)
          .blockColor(colors(this.isDark).primary)
          .trackColor(colors(this.isDark).surfaceContainerHighest)
          .onChange((value: number, mode: SliderChangeMode): void => {
            const start: number = this.nodeSliderStart;
            const end: number = this.nodeSliderEnd;
            const next: number = Math.max(1, Math.min(Math.round(value), maxStd));
            if (next >= end) {
              this.applyNodeSlider(start, Math.max(next, end));
            } else {
              this.applyNodeSlider(next, end);
            }
            if (mode === SliderChangeMode.End) {
              this.applyNodeSlider(this.nodeSliderStart, this.nodeSliderEnd);
            }
          });
      }
      .width('100%');
    } else {
      Row({ space: 12 }) {
        Column() {
          Text($r('app.string.occurrence_node')).fontSize(11)
            .fontColor(colors(this.isDark).onSurfaceVariant).margin({ bottom: 4 });
          TextInput({ text: this.node, placeholder: $r('app.string.settings_display_node') })
            .height(40).borderRadius(14)
            .backgroundColor(colors(this.isDark).surfaceContainerLowest)
            .type(InputType.Number)
            .onChange((v: string): void => {
              this.node = v;
            });
        }
        .layoutWeight(1)
        Column() {
          Text($r('app.string.occurrence_step')).fontSize(11)
            .fontColor(colors(this.isDark).onSurfaceVariant).margin({ bottom: 4 });
          TextInput({ text: this.step, placeholder: $r('app.string.cmp_count_placeholder') })
            .height(40).borderRadius(14)
            .backgroundColor(colors(this.isDark).surfaceContainerLowest)
            .type(InputType.Number)
            .onChange((v: string): void => {
              this.step = v;
            });
        }
        .layoutWeight(1)
      }
      .width('100%');
    }
  }

  /** 删除/冲突通用确认弹层 (遮罩 + 居中卡片, 对齐本仓 AlertDialog 惯例)。 */
  @Builder
  QuestionDialog(title: ResourceStr, message: string, confirmText: ResourceStr, destructive: boolean) {
    Column() {
      Column() {
        Text(title)
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 8 });
        Text(message)
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 20, right: 20, bottom: 16 });
        Row() {
          Button($r('app.string.back'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .onClick(() => {
              this.showDeleteConfirm = false;
            });
          Button(confirmText)
            .fontSize(14)
            .fontColor(destructive ? colors(this.isDark).error : colors(this.isDark).onPrimary)
            .backgroundColor(destructive ? 'transparent' : colors(this.isDark).primary)
            .margin({ left: 16 })
            .onClick(() => {
              this.confirmDelete();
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
    .width('100%').height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.showDeleteConfirm = false;
    });
  }

  @Builder
  ConflictDialog() {
    Column() {
      Column() {
        Text($r('app.string.conflict_detail_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .padding({ left: 20, right: 20, top: 20, bottom: 8 });
        Column() {
          ForEach(this.conflictLines, (line: string): void => {
            Text(line)
              .fontSize(13)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .margin({ top: 4 });
          }, (line: string) => line);
        }
        .padding({ left: 20, right: 20, bottom: 16 })
        .alignItems(HorizontalAlign.Start);
        Row() {
          Button($r('app.string.conflict_detail_go_back'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .backgroundColor('transparent')
            .onClick(() => {
              this.cancelConflict();
            });
          Button($r('app.string.conflict_detail_save_anyway'))
            .fontSize(14)
            .fontColor(colors(this.isDark).error)
            .backgroundColor('transparent')
            .margin({ left: 16 })
            .onClick(() => {
              this.confirmConflictSave();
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
    .width('100%').height('100%')
    .backgroundColor('#66000000')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.cancelConflict();
    });
  }
}

// ═══════════════════════════════════════════════════════════
//  OccurrenceStepper — 弹层内数字步进器 (SDK 无 RangeSlider 的整数档退化;
//  形制对齐 AddCoursePage.NumberStepper, 独立定义避免跨页耦合)
// ═══════════════════════════════════════════════════════════

@Component
struct OccurrenceStepper {
  @Prop min: number = 1;
  @Prop max: number = 12;
  @Prop value: number = 1;
  @Prop isDark: boolean = false;
  onValueChange?: (v: number) => void;

  build() {
    Row() {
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
              if (this.onValueChange) {
                this.onValueChange(this.value + 1);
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
              if (this.onValueChange) {
                this.onValueChange(this.value - 1);
              }
            }
          });
      }
      .margin({ left: 10 });
    }
    .height(44)
    .padding({ left: 14, right: 14 })
    .borderRadius(18)
    .backgroundColor(colors(this.isDark).surfaceContainerLowest)
    .border({
      width: 1,
      color: colors(this.isDark).outlineVariant,
      style: BorderStyle.Solid
    });
  }
}

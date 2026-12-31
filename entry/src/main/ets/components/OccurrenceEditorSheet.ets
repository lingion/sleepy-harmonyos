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
 * 最终写入由 ScheduleRepository.saveOccurrence 单事务完成。
 *
 * UI 口径 (对齐 kt + M3 字节码):
 *   - 壳 = M3 ModalBottomSheet: scrim #52000000(0.32) / surfaceContainerLow /
 *     顶角 28 / DragHandle 32×4@0.4 上下 22; 内容 padding 16 + spacedBy(12)。
 *   - 字段 = SleepyFilledTextField (kt TextField(fieldShape, fieldColors))。
 *   - 菜单/保存按钮双分支: liquid_glass → DialogActionButtons;
 *     classic → SleepyGlassActionButton Material 档 (min40/large16/h24v8/14Medium)。
 *   - 决策弹窗 = M3 AlertDialog (kt OccurrenceSaveDialogHost): 24 padding /
 *     headlineSmall 标题 / bodyMedium 正文 max300 滚动 / DialogActionButtons。
 *   - 节次标准域 = 共享 IntRangeSlider 双头整数区间 + 幽灵基线。
 */
import { BusinessError } from '@kit.BasicServicesKit';
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { ScheduleRepository } from '../model/ScheduleRepository';
import {
  CourseOccurrence, CourseOccurrences, copyCourse, entitiesEqual, maxStandardNode
} from '../model/CourseOccurrence';
import { effectiveCourseTime, parseTimeSlotRows } from '../utils/TimeTableUtils';
import { semesterStatus, SemesterStatus } from '../utils/DateUtils';
import { HolidayTransferEntry } from '../utils/WeekDisplayResolver';
import { HolidayTransferOps } from '../utils/HolidayTransferOps';
import { getHolidayTransfers } from '../utils/AppPrefs';
import { releaseBackLayers, syncBackLayer } from '../utils/BackLayers';
import { OccurrenceSaveDialogs } from '../utils/OccurrenceSaveDialogs';
import { colors, SleepyTypography, SleepyShapes } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';
import { IntRangeSlider } from './IntRangeSlider';
import { MaterialCalendarDialog } from './MaterialCalendarDialog';
import { withAlpha } from '../utils/HolidayGrey';
import { SleepyFilledTextField } from './SleepyFilledTextField';
import { TimePickerField } from './DateTimePickers';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from './DockThemeSelector';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim, sheetScrim,
  sheetBackground, sheetBottomRadius, sheetGlassOuterInset, sheetTopRadius,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  dialogShellBackground, dialogShellBlur, dialogActionsInConfirmSlot,
  dialogBlurOptions
} from './GlassDialogShell';
import { SettingsLayout } from './SettingsLayout';

/** 无效 HH:mm 判定 (手工解析, 禁 regex)。 */
function isValidHm(value: string): boolean {
  const parts: string[] = value.trim().split(':');
  // 小时必须两位 (安卓 LocalTime.parse 同口径), 调用处按固定位置截取时与分
  if (parts.length !== 2 || parts[0].length !== 2 || parts[1].length !== 2) {
    return false;
  }
  const h: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  return Number.isInteger(h) && Number.isInteger(m) && parts[0].indexOf('.') < 0 && parts[1].indexOf('.') < 0 && h >= 0 && h <= 23 && m >= 0 && m <= 59;
}

function formatYmd(y: number, m0: number, d: number): string {
  return `${y}-${String(m0 + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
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
  /** 底座主题 — kt glass = LocalUiStyle.LiquidGlass && LocalGlassHost != null,
   *  菜单/保存按钮双形态分支 (OccurrenceEditor.kt:150-170 / :232-243) */
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;
  /** 打开即表单态 (入口已表达调整意图) — 对齐 Android startInEdit */
  @Prop startInEdit: boolean = false;
  /** 浮卡“删除本次”直达确认弹窗。 */
  @Prop startDeleteConfirm: boolean = false;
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
  @State @Watch('syncBackLayers') showDeleteConfirm: boolean = false;
  @State @Watch('syncBackLayers') showConflictConfirm: boolean = false;
  @State conflictLines: string[] = [];
  /** 双头滑杆本地显示值: 起点/终点均在 1..maxStandardNode */
  @State nodeSliderStart: number = 1;
  @State nodeSliderEnd: number = 1;
  /** 打开弹层时的原始区间, 用于恢复 Android 幽灵基线 */
  private ghostBaseline: [number, number] = [1, 1];
  private maxStandard: number = 1;
  /** 冲突确认挂起期间暂存的替换单周行 */
  private stagedReplacement: CourseEntity | null = null;
  private stagedSnapshot: CourseEntity[] = [];
  private stagedTransfers: HolidayTransferEntry[] = [];
  private stagedPeriod: PeriodTableEntity | null = null;

  private dateController: CustomDialogController | null = null;

  aboutToAppear(): void {
    this.resetForm();
  }

  aboutToDisappear(): void {
    this.closeDatePicker();
    releaseBackLayers(this);
  }

  /** 返回键先关确认弹层, 再轮到编辑弹层本身 */
  private syncBackLayers(): void {
    syncBackLayer(this, 'delete', this.showDeleteConfirm, (): void => { this.showDeleteConfirm = false; });
    syncBackLayer(this, 'conflict', this.showConflictConfirm, (): void => { this.cancelConflict(); });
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
    this.showDeleteConfirm = this.startDeleteConfirm;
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
      const snapshot: CourseEntity[] = await this.repo.getCourses(table.id);
      const period: PeriodTableEntity | null = await this.repo.effectivePeriodTable(table.id);
      const saved: boolean = await this.writeOccurrence(occ, null, table, snapshot, transfers, period);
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
      const period: PeriodTableEntity | null = await repo.effectivePeriodTable(table.id);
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
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.occurrence_invalid_date'));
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
        this.stagedSnapshot = snapshot;
        this.stagedTransfers = transfers;
        this.stagedPeriod = period;
        // kt confirmConflicts: details.joinToString("\n") 不截断, 弹窗正文 max300 滚动
        this.conflictLines = details;
        this.showConflictConfirm = true;
        return;
      }
      const saved: boolean = await this.writeOccurrence(occ, replacement, table,
        snapshot, transfers, period);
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
      const saved: boolean = await this.writeOccurrence(occ, replacement, table,
        this.stagedSnapshot, this.stagedTransfers, this.stagedPeriod);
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

  /** 返回 false 表示期望快照已变化，保存被并发守卫拦截。 */
  private async writeOccurrence(occ: CourseOccurrence, replacement: CourseEntity | null,
    table: TimeTableEntity, snapshot: CourseEntity[], transfers: HolidayTransferEntry[],
    period: PeriodTableEntity | null): Promise<boolean> {
    const repo: ScheduleRepository | null = this.repo;
    if (repo === null) {
      return false;
    }
    return await repo.saveOccurrence(occ, replacement, snapshot, table, transfers, period);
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
          .backgroundColor(sheetScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
          .onClick(() => {
            if (!this.busy) {
              this.hide();
            }
          });
        // 底部卡片 — M3 ModalBottomSheet: surfaceContainerLow + 顶角 28 + DragHandle
        // (BottomSheetDefaults, 同 CourseDetailSheet/ScheduleConflictBottomSheet 三件套)
        Column() {
          // M3 BottomSheetDefaults.DragHandle: 32×4, extraLarge28, onSurfaceVariant@0.4, 上下 22
          Column() {
            Row()
              .width(32).height(4)
              .borderRadius(28)
              .backgroundColor(withAlpha(colors(this.isDark).onSurfaceVariant, 0.4));
          }
          .width('100%')
          .padding({ top: 22, bottom: 22 })
          .alignItems(HorizontalAlign.Center);
          Scroll() {
            // kt Column padding(Spacing.md=16) + Arrangement.spacedBy(12)
            Column({ space: 12 }) {
              Text(this.occurrence !== null ? this.occurrence.course.courseName : '')
                .fontSize(SleepyTypography.titleLarge.fontSize)
                .lineHeight(SleepyTypography.titleLarge.lineHeight)
                .fontColor(colors(this.isDark).onSurface)
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis });
              Text(this.occurrence !== null
                ? `${this.occurrence.displayDate} · ${this.occurrence.course.nodeString()}` : '')
                .fontSize(SleepyTypography.bodyMedium.fontSize)
                .lineHeight(SleepyTypography.bodyMedium.lineHeight)
                .fontColor(colors(this.isDark).onSurfaceVariant);
              if (!this.editing) {
                if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
                  // kt glass 分支: DialogActionButtons (OccurrenceEditor.kt:151-160)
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
                    .width('100%');
                } else {
                  // kt 非玻璃分支: 两个全宽 SleepyGlassActionButton(tonal) 纵排
                  // (kt:162-169, Material 分支 = min40 + large16 + h24v8 + labelLarge14 Medium,
                  //  GlasmioChromeBridge.kt:458-499); 间距由外层 spacedBy(12) 提供
                  Button($r('app.string.occurrence_adjust'))
                    .width('100%')
                    .constraintSize({ minHeight: 40 })
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(colors(this.isDark).onSecondaryContainer)
                    .backgroundColor(colors(this.isDark).secondaryContainer)
                    .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                    .borderRadius(SleepyShapes.large)
                    .enabled(!this.busy)
                    .onClick(() => {
                      this.editing = true;
                    });
                  Button($r('app.string.occurrence_delete'))
                    .width('100%')
                    .constraintSize({ minHeight: 40 })
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(colors(this.isDark).onErrorContainer)
                    .backgroundColor(colors(this.isDark).errorContainer)
                    .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                    .borderRadius(SleepyShapes.large)
                    .enabled(!this.busy)
                    .onClick(() => {
                      this.requestDelete();
                    });
                }
              } else {
                // ── 上课日期 ──
                this.DateRow();
                // ── 节次 (标准域步进器 / 越界域文本框) ──
                this.NodeRow();
                // ── 自定义本次起止时间 ──
                Row() {
                  Toggle({ type: ToggleType.Checkbox, isOn: this.custom })
                    .selectedColor(colors(this.isDark).primary)
                    .onChange((on: boolean) => {
                      if (on === this.custom) {
                        return;
                      }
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
                    .fontSize(SettingsLayout.itemStyle.fontSize)
                    .lineHeight(SettingsLayout.itemStyle.lineHeight)
                    .fontColor(colors(this.isDark).onSurface)
                    .layoutWeight(1);
                }
                .width('100%');
                if (this.custom) {
                  Row({ space: 12 }) {
                    // 起止时间只能走选择器, 与添加课程页同一控件, 不接受手输
                    Column() {
                      TimePickerField({
                        value: this.start,
                        label: getContext(this).resourceManager.getStringSync($r('app.string.occurrence_start')),
                        isDark: this.isDark,
                        onValueChange: (v: string): void => {
                          this.start = v;
                        }
                      });
                    }
                    .layoutWeight(1)
                    .enabled(!this.busy);
                    Column() {
                      TimePickerField({
                        value: this.end,
                        label: getContext(this).resourceManager.getStringSync($r('app.string.occurrence_end')),
                        isDark: this.isDark,
                        onValueChange: (v: string): void => {
                          this.end = v;
                        }
                      });
                    }
                    .layoutWeight(1)
                    .enabled(!this.busy);
                  }
                  .width('100%');
                }
                // ── 地点/教室 ──
                // 标签复用整组编辑器同一字段键 course_room (kt:225-227)
                SleepyFilledTextField({
                  value: this.room,
                  label: $r('app.string.course_room'),
                  isDark: this.isDark,
                  fieldEnabled: !this.busy,
                  onValueChange: (v: string): void => {
                    this.room = v;
                  }
                })
                  .width('100%');
                if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
                  // kt glass 分支: DialogActionButtons (kt:232-237)
                  DialogActionButtons({
                    confirmText: getContext(this).resourceManager.getStringSync(
                      this.busy ? $r('app.string.occurrence_busy') : $r('app.string.occurrence_save')),
                    onConfirm: (): void => {
                      this.requestSave();
                    },
                    confirmEnabled: !this.busy,
                    isDark: this.isDark
                  })
                    .width('100%');
                } else {
                  // kt 非玻璃分支: SleepyGlassActionButton Material = min40/large16/h24v8/14Medium
                  Button(this.busy ? $r('app.string.occurrence_busy') : $r('app.string.occurrence_save'))
                    .width('100%')
                    .constraintSize({ minHeight: 40 })
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(colors(this.isDark).onPrimary)
                    .backgroundColor(colors(this.isDark).primary)
                    .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                    .borderRadius(SleepyShapes.large)
                    .enabled(!this.busy)
                    .onClick(() => {
                      this.requestSave();
                    });
                }
              }
              if (this.error.length > 0) {
                // kt error?.let { Text(it, color=error) } — 无 style = M3 默认 bodyLarge
                Text(this.error)
                  .fontSize(SleepyTypography.bodyLarge.fontSize)
                  .lineHeight(SleepyTypography.bodyLarge.lineHeight)
                  .fontColor(colors(this.isDark).error);
              }
              Row().height(16);
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
          }
          .width('100%')
          .constraintSize({ maxHeight: '70%' })
          .scrollBar(BarState.Off)
          .align(Alignment.TopStart);
        }
        // 液态玻璃主题: 透明模糊载体、四周留边、顶 36 底 20; 经典主题保持 surfaceContainerLow 顶角 28
        .width(`calc(100% - ${sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) * 2}vp)`)
        .margin({ bottom: sheetGlassOuterInset(this.dockTheme === DOCK_THEME_LIQUID_GLASS) })
        .clip(true)
        .backgroundColor(sheetBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .backgroundBlurStyle(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE, dialogBlurOptions(this.isDark))
        .borderRadius({
          topLeft: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), topRight: sheetTopRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS),
          bottomLeft: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS), bottomRight: sheetBottomRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS)
        })
        // 卡片自己收下点击, 不能漏给遮罩, 否则点内容区会误关弹窗
        .onClick((): void => {});
      }
      // ── 删除确认弹层 (对齐 dialogs.ask destructive) ──
      if (this.showDeleteConfirm && this.occurrence !== null) {
        this.QuestionDialog($r('app.string.occurrence_delete_title'),
          `${this.occurrence.course.courseName}\n${this.occurrence.displayDate} · ${this.occurrence.course.nodeString()}`,
          getContext(this).resourceManager.getStringSync($r('app.string.occurrence_delete')), true);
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

  /** 上课日期行 — 点击弹应用内日历, 只收展示日原样或学期范围内日期。 */
  @Builder
  DateRow() {
    // kt Surface(shape=groupShape()=large16, color=surfaceContainer)
    // + Row padding(16) spacedBy(12) + 左列 labelMedium 标签 + bodyLarge 值
    Column() {
      Row({ space: 12 }) {
        Column() {
          Text($r('app.string.occurrence_date'))
            .fontSize(SleepyTypography.labelMedium.fontSize)
            .lineHeight(SleepyTypography.labelMedium.lineHeight)
            .fontColor(colors(this.isDark).onSurfaceVariant);
          Text(this.date)
            .fontSize(SettingsLayout.itemStyle.fontSize)
            .lineHeight(SettingsLayout.itemStyle.lineHeight)
            .fontColor(colors(this.isDark).onSurface);
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start);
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
      .borderRadius(SleepyShapes.large)
      .backgroundColor(colors(this.isDark).surfaceContainer);
    }
    .width('100%')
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
    this.closeDatePicker();
    // 应用内日历 (随应用深浅色与底座主题); 学期外日期置灰, 对齐安卓 SelectableDates
    this.dateController = new CustomDialogController({
      builder: MaterialCalendarDialog({
        value: this.date,
        isDark: this.isDark,
        isSelectable: (y: number, m0: number, d: number): boolean => this.dateSelectable(y, m0, d),
        onConfirm: (result: DatePickerResult): void => {
          const now: Date = new Date();
          this.date = formatYmd(result.year ?? now.getFullYear(), result.month ?? now.getMonth(),
            result.day ?? now.getDate());
          this.error = '';
        },
        onDismiss: (): void => { this.closeDatePicker(); }
      }),
      customStyle: true,
      alignment: DialogAlignment.Center,
      autoCancel: true
    });
    this.dateController.open();
  }

  private dateSelectable(y: number, m0: number, d: number): boolean {
    const occ: CourseOccurrence | null = this.occurrence;
    const table: TimeTableEntity | null = this.table;
    if (occ === null || table === null) {
      return false;
    }
    return formatYmd(y, m0, d) === occ.displayDate
      || semesterStatus(table.startDate, table.maxWeek, new Date(y, m0, d)) === SemesterStatus.IN_RANGE;
  }

  private closeDatePicker(): void {
    if (this.dateController !== null) {
      this.dateController.close();
      this.dateController = null;
    }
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
    .width('100%');
  }

  @Builder
  NodeRowInner(course: CourseEntity, maxStd: number) {
    if (this.standardRange(course, maxStd) && maxStd >= 1) {
      // Android OccurrenceEditor.kt:192-205 — IntRangeSlider 双头整数区间 +
      // 幽灵基线 (initialStart/initialEnd = 打开弹层时的原始区间)。
      IntRangeSlider({
        summary: this.nodeSliderSummary(),
        minValue: 1,
        maxValue: maxStd,
        startValue: this.nodeSliderStart,
        endValue: this.nodeSliderEnd,
        initialStart: this.ghostBaseline[0],
        initialEnd: this.ghostBaseline[0] + this.ghostBaseline[1] - 1,
        isDark: this.isDark,
        onValueChange: (start: number, end: number): void => {
          this.applyNodeSlider(start, end);
        }
      })
        .width('100%');
    } else {
      Row({ space: 12 }) {
        // kt TextField(node/step, label, fieldShape, fieldColors) — 共享填充字段
        SleepyFilledTextField({
          value: this.node,
          label: $r('app.string.occurrence_node'),
          isDark: this.isDark,
          numeric: true,
          fieldEnabled: !this.busy,
          onValueChange: (v: string): void => {
            this.node = v;
          }
        })
          .layoutWeight(1)
        SleepyFilledTextField({
          value: this.step,
          label: $r('app.string.occurrence_step'),
          isDark: this.isDark,
          numeric: true,
          fieldEnabled: !this.busy,
          onValueChange: (v: string): void => {
            this.step = v;
          }
        })
          .layoutWeight(1)
      }
      .width('100%');
    }
  }

  /** 删除确认弹层 — kt OccurrenceSaveDialogHost (kt:99-121):
   *  glass = GlassAlertDialog 原生壳 (320/34/h30v22-4/17-21 标题/16-19 正文/scrim0.2|0.48),
   *          DialogActionButtons 在 confirm 槽;
   *  classic = M3 AlertDialog (surfaceContainerHigh/28/84% + headlineSmall 标题底16
   *          + bodyMedium 正文 max300 滚动 + Spacer16 + DialogActionButtons 在 text 尾)。 */
  @Builder
  QuestionDialog(title: ResourceStr, message: string, confirmText: string, destructive: boolean) {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        Column() {
          Column() {
            Text(title)
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              Text(message)
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            }
            .width('100%')
            .constraintSize({ maxHeight: 300 })
            .scrollBar(BarState.Off)
            .align(Alignment.TopStart);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: confirmText,
            onConfirm: (): void => {
              this.confirmDelete();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_go_back')),
            onDismiss: (): void => {
              this.showDeleteConfirm = false;
            },
            destructive: destructive,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width('100%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        // 卡片自己收下点击, 不能漏给遮罩, 否则点内容区会误关弹窗
        .onClick((): void => {});
      } else {
        Column() {
          Text(title)
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .margin({ bottom: 16 });
          Scroll() {
            Text(message)
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .lineHeight(SleepyTypography.bodyMedium.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');
          }
          .width('100%')
          .constraintSize({ maxHeight: 300 })
          .scrollBar(BarState.Off)
          .align(Alignment.TopStart);
          Row().height(16);
          DialogActionButtons({
            confirmText: confirmText,
            onConfirm: (): void => {
              this.confirmDelete();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_go_back')),
            onDismiss: (): void => {
              this.showDeleteConfirm = false;
            },
            destructive: destructive,
            isDark: this.isDark
          })
            .width('100%');
        }
        .padding(24)
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(28)
        .width(dialogShellWidth(false))
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        // 卡片自己收下点击, 不能漏给遮罩, 否则点内容区会误关弹窗
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.showDeleteConfirm = false;
    });
  }

  /** 冲突确认弹层 — 同 OccurrenceSaveDialogHost: details.joinToString("\n")
   *  不截断, 正文 heightIn(max=300).verticalScroll; 按钮 confirm=save_anyway (destructive);
   *  glass/classic 双分支同 QuestionDialog (kt:99-121)。 */
  @Builder
  ConflictDialog() {
    Column() {
      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        Column() {
          Column() {
            Text($r('app.string.conflict_detail_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Scroll() {
              Text(this.conflictLines.join('\n'))
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');
            }
            .width('100%')
            .constraintSize({ maxHeight: 300 })
            .scrollBar(BarState.Off)
            .align(Alignment.TopStart);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_save_anyway')),
            onConfirm: (): void => {
              this.confirmConflictSave();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_go_back')),
            onDismiss: (): void => {
              this.cancelConflict();
            },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width('100%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        // 卡片自己收下点击, 不能漏给遮罩, 否则点内容区会误关弹窗
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.conflict_detail_title'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .lineHeight(SleepyTypography.titleLarge.lineHeight)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .margin({ bottom: 16 });
          Scroll() {
            Text(this.conflictLines.join('\n'))
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .lineHeight(SleepyTypography.bodyMedium.lineHeight)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');
          }
          .width('100%')
          .constraintSize({ maxHeight: 300 })
          .scrollBar(BarState.Off)
          .align(Alignment.TopStart);
          Row().height(16);
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_save_anyway')),
            onConfirm: (): void => {
              this.confirmConflictSave();
            },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.conflict_detail_go_back')),
            onDismiss: (): void => {
              this.cancelConflict();
            },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .padding(24)
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .borderRadius(28)
        .width(dialogShellWidth(false))
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        // 卡片自己收下点击, 不能漏给遮罩, 否则点内容区会误关弹窗
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%')
    .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.cancelConflict();
    });
  }
}

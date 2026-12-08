/**
 * SmartPeriodEditor — 智慧节次编辑器（自动模式）
 * 1:1 移植 SmartPeriodEditor.kt (683 lines)
 *
 * 结构对齐 Android(kt 行号锚点):
 *   kt:87-96  updateConfig 校验闸: 全部变更唯一入口, 非法 → rejectedChange + Toast 不外传
 *   kt:151    内联校验错误行 (rejectedChange ?: validationError)
 *   kt:161    添加课时 chips (30 短 / 60 长)
 *   kt:182    分组区 Duration (slotCount = 总节数, label = N, hint = duration_min_one_period)
 *   kt:225    添加课间 chips (10 短 / 30 长)
 *   kt:246    分组区 Break (slotCount = 总节数-1, label = N.5, hint = break_min_two_periods)
 *   kt:298    预览: 空→empty_placeholder; 行尾 duration 后缀; transition 用 break_continuous_n
 *             (替换旧 cmp_transition_prefix 拼接, Android 真源用 break_continuous_n 双参)
 *   kt:579    NumberField: 纯数字 ≤4 位, 非法/拒绝 → 恢复旧文本
 *   startTime 字段 Android 为弹窗式 (DateTimePickers.kt:542-549 字段禁手输)
 *   dbgTagPrefix 调试台语义标签无鸿蒙对应, 记档不造轮子。
 *
 * ArkTS 说明：ArkUI 的 build()/@Builder 体内只允许 UI 语法，
 * 不能写 const 声明 —— 取色/派生值一律走私有方法。
 */


import { SmartPeriodConfig, BreakOption, DurationOption, TimeSlotRow,
  remapDurationAssignmentsAfterDeletion } from '../model/ScheduleData';
import { promptAction } from '@kit.ArkUI';
import { WakeUpColorScheme, SleepyTypography, colors } from '../theme/Theme';

/** 分组卡片网格间距 (Android GlassControlLayout.controlGap) */
const GRID_GAP: number = 6;
/** 分组卡片最小触达 (Android GlassControlLayout.touchTarget) */
const GRID_CELL: number = 44;

/** "HH:mm" → 当天 Date (TimePickerDialog.selected 用); 无效回退 08:00 */
function parseTimeOfDay(raw: string): Date {
  const parts: string[] = raw.split(':');
  const now: Date = new Date();
  const h: number = parts.length > 0 && !Number.isNaN(parseInt(parts[0], 10))
    ? parseInt(parts[0], 10) : 8;
  const m: number = parts.length > 1 && !Number.isNaN(parseInt(parts[1], 10))
    ? parseInt(parts[1], 10) : 0;
  return new Date(now.getFullYear(), now.getMonth(), now.getDate(),
    Math.min(Math.max(h, 0), 23), Math.min(Math.max(m, 0), 59));
}

/** variant() 的补丁形状 — Kotlin data class copy 等价 */
interface SmartPeriodConfigPatch {
  startTime?: string;
  periodMinutes?: number;
  totalPeriods?: number;
  breaks?: BreakOption[];
  transitionAssignments?: Array<number | null>;
  durations?: DurationOption[];
  periodAssignments?: Array<number | null>;
}

/** pad2 — 弹窗回填 HH:mm 用 */
function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

@Component
export struct SmartPeriodEditor {
  @Link config: SmartPeriodConfig;
  onConfigChange?: (config: SmartPeriodConfig) => void;
  @Prop isDark: boolean = false;
  /** kt:86 rejectedChange — 校验失败类型哨兵, -1 = 无 */
  @State rejectedChange: number = -1;
  /** 实测编辑区宽度, 分组卡片网格按宽定列 (Android BoxWithConstraints) */
  @State editorWidth: number = 0;

  // ── kt:87-96 updateConfig 校验闸 ──
  /**
   * 全部变更的唯一入口: 验证候选配置, 合法 → 外传 onConfigChange 并清 rejectedChange;
   * 非法 → rejectedChange 置位 + Toast, 不外传。
   */
  private updateConfig(candidate: SmartPeriodConfig): boolean {
    const err: number | null = candidate.validationError();
    this.rejectedChange = err === null ? -1 : err;
    if (err !== null) {
      promptAction.showToast({ message: this.errorMessage(err) });
      return false;
    }
    if (this.onConfigChange) {
      this.onConfigChange(candidate);
    }
    return true;
  }

  /** SPV_* → 错误文案 (kt:311-316 messageResId) */
  private errorMessage(err: number): string {
    const rm = getContext(this).resourceManager;
    if (err === SmartPeriodConfig.SPV_START_TIME) {
      return rm.getStringSync($r('app.string.smart_period_invalid_start'));
    }
    if (err === SmartPeriodConfig.SPV_PERIOD_COUNT) {
      return rm.getStringSync($r('app.string.smart_period_invalid_count'));
    }
    if (err === SmartPeriodConfig.SPV_DURATION) {
      return rm.getStringSync($r('app.string.smart_period_invalid_duration'));
    }
    return rm.getStringSync($r('app.string.smart_period_exceeds_day'));
  }

  /** kt:151 内联错误行数据源: rejectedChange 优先, 否则当前配置自身校验结果 */
  private currentError(): number | null {
    if (this.rejectedChange !== -1) {
      return this.rejectedChange;
    }
    return this.config.validationError();
  }

  // ── 配置变体构造 — Kotlin copy 等价 ──
  private variant(patch: SmartPeriodConfigPatch): SmartPeriodConfig {
    return new SmartPeriodConfig({
      startTime: patch.startTime !== undefined ? patch.startTime : this.config.startTime,
      periodMinutes: patch.periodMinutes !== undefined ? patch.periodMinutes : this.config.periodMinutes,
      totalPeriods: patch.totalPeriods !== undefined ? patch.totalPeriods : this.config.totalPeriods,
      breaks: patch.breaks !== undefined ? patch.breaks : this.config.breaks,
      transitionAssignments: patch.transitionAssignments !== undefined
        ? patch.transitionAssignments : this.config.transitionAssignments,
      durations: patch.durations !== undefined ? patch.durations : this.config.durations,
      periodAssignments: patch.periodAssignments !== undefined
        ? patch.periodAssignments : this.config.periodAssignments
    });
  }

  /** 当前主题色 */
  private palette(): WakeUpColorScheme {
    return colors(this.isDark);
  }

  /** 位置卡片网格列数 — 按实测宽度 1..8 列 (kt:447 coerceIn(1, 8)) */
  private cardsPerRow(): number {
    if (this.editorWidth <= 0) {
      return 8;
    }
    const raw: number = Math.floor((this.editorWidth + GRID_GAP) / (GRID_CELL + GRID_GAP));
    return Math.min(Math.max(raw, 1), 8);
  }

  /** 网格列模板 */
  private gridTemplate(): string {
    return `repeat(${this.cardsPerRow()}, 1fr)`;
  }

  /** 0..slotCount-1 索引数组 — Grid ForEach 用 */
  private slotIndexes(slotCount: number): number[] {
    const out: number[] = [];
    for (let i = 0; i < slotCount; i++) {
      out.push(i);
    }
    return out;
  }

  /** 分组节内卡片总数: break = N-1, duration = N (kt:333/:361) */
  private slotCountFor(isBreak: boolean): number {
    const capped: number = Math.min(Math.max(this.config.totalPeriods, 0), SmartPeriodConfig.MAX_PERIODS_PER_DAY);
    return isBreak ? Math.max(0, capped - 1) : capped;
  }

  /** 分组色(isBreak/索引寻址): 长课时或长课间 → primary, 否则 tertiary */
  private groupColorAt(isBreak: boolean, idx: number): string {
    const p: WakeUpColorScheme = this.palette();
    const opt: BreakOption | DurationOption = isBreak
      ? this.config.breaks[idx]
      : this.config.durations[idx];
    return opt.isLong ? p.primary : p.tertiary;
  }

  /** 分组标题 (Kotlin displayLabel) */
  private headerTextAt(isBreak: boolean, idx: number): string {
    const opt: BreakOption | DurationOption = isBreak
      ? this.config.breaks[idx]
      : this.config.durations[idx];
    return opt.displayLabel(idx);
  }

  /** 卡片标签: break = N.5 / duration = N (kt:336/:364) */
  private slotLabel(isBreak: boolean, posIdx: number): string {
    return isBreak ? `${posIdx + 1}.5` : `${posIdx + 1}`;
  }

  // ── break 分钟数增减 ──
  /** kt:261-265/:197-201 — 分组分钟数绝对值 setter (数字字段回调), 闸门决定去留 */
  private setBreakMinutes(groupIdx: number, v: number): boolean {
    const next: BreakOption[] = this.config.breaks.map(
      (b: BreakOption, i: number): BreakOption => {
        if (i !== groupIdx) {
          return b;
        }
        return new BreakOption({ minutes: v, isLong: b.isLong, label: b.label });
      });
    return this.updateConfig(this.variant({ breaks: next }));
  }

  /** kt:197-201 duration 分组分钟数 setter (数字字段回调), 闸门决定去留 */
  private setDurationMinutes(groupIdx: number, v: number): boolean {
    const next: DurationOption[] = this.config.durations.map(
      (d: DurationOption, i: number): DurationOption => {
        if (i !== groupIdx) {
          return d;
        }
        return new DurationOption({ minutes: v, isLong: d.isLong, label: d.label });
      });
    return this.updateConfig(this.variant({ durations: next }));
  }

  /** 分组头数字字段统一回调: break → setBreakMinutes, duration → setDurationMinutes */
  private setGroupMinutes(isBreak: boolean, groupIdx: number, v: number): boolean {
    return isBreak ? this.setBreakMinutes(groupIdx, v) : this.setDurationMinutes(groupIdx, v);
  }

  /** 分组头数字字段 value: 该分组当前分钟数 */
  private groupMinutesAt(isBreak: boolean, groupIdx: number): number {
    return isBreak ? this.config.breaks[groupIdx].minutes : this.config.durations[groupIdx].minutes;
  }

  /** 删除某个 duration 组 — 课时分配索引顺延 (remapDurationAssignmentsAfterDeletion) */
  private removeDuration(groupIdx: number): void {
    this.updateConfig(this.variant({
      durations: this.config.durations.filter((d: DurationOption, i: number): boolean => i !== groupIdx),
      periodAssignments: remapDurationAssignmentsAfterDeletion(this.config.periodAssignments, groupIdx)
    }));
  }

  /** 删除某个 break 组 — 同时顺延 transition assignment 索引 */
  /** kt:276-291: == 删组置空 + > 删组减一 */
  private removeBreak(groupIdx: number): void {
    const nextAssigns: Array<number | null> = this.config.effectiveAssignments().map(
      (a: number | null): number | null => {
        if (a === groupIdx) {
          return null;
        }
        return a !== null && a > groupIdx ? a - 1 : a;
      });
    this.updateConfig(this.variant({
      breaks: this.config.breaks.filter((b: BreakOption, i: number): boolean => i !== groupIdx),
      transitionAssignments: nextAssigns
    }));
  }

  /** kt:266-275 transition toggle — 同组再点清空, 跨组互斥 */
  private toggleTransitionAssignment(posIdx: number, groupIdx: number): void {
    const assigns: Array<number | null> = this.config.effectiveAssignments();
    const next = assigns.slice();
    const cur: number | null = next[posIdx];
    next[posIdx] = cur === groupIdx ? null : groupIdx;
    this.updateConfig(this.variant({ transitionAssignments: next }));
  }

  /** kt:202-211 period toggle — 同构 */
  private togglePeriodAssignment(posIdx: number, groupIdx: number): void {
    const assigns: Array<number | null> = this.config.effectivePeriodAssignments();
    const next = assigns.slice();
    const cur: number | null = next[posIdx];
    next[posIdx] = cur === groupIdx ? null : groupIdx;
    this.updateConfig(this.variant({ periodAssignments: next }));
  }

  /** kt:225-243 添加课间分组 */
  private addBreak(isLong: boolean): void {
    this.updateConfig(this.variant({
      breaks: this.config.breaks.concat([
        new BreakOption({ minutes: isLong ? 30 : 10, isLong: isLong })])
    }));
  }

  /** kt:161-179 添加课时分组 */
  private addDuration(isLong: boolean): void {
    this.updateConfig(this.variant({
      durations: this.config.durations.concat([
        new DurationOption({ minutes: isLong ? 60 : 30, isLong: isLong })])
    }));
  }

  /** kt:125 每节时长 setter — 闸门决定去留 */
  private setPeriodMinutes(v: number): boolean {
    return this.updateConfig(this.variant({ periodMinutes: v }));
  }

  /** kt:126 总节数 setter */
  private setTotalPeriods(v: number): boolean {
    return this.updateConfig(this.variant({ totalPeriods: v }));
  }

  /** kt:143-149 开始时间 setter — 弹窗产物恒为合法 HH:mm */
  private applyStartTime(v: string): void {
    this.updateConfig(this.variant({ startTime: v }));
  }

  /** Android TimePickerField 弹窗式 (DateTimePickers.kt:542-549 禁手输) */
  private openStartTimePicker(): void {
    TimePickerDialog.show({
      selected: parseTimeOfDay(this.config.startTime),
      useMilitaryTime: true,
      onAccept: (result: TimePickerResult) => {
        const h: number = result.hour || 0;
        const m: number = result.minute || 0;
        this.applyStartTime(`${pad2(h)}:${pad2(m)}`);
      }
    });
  }

  build() {
    Column() {
      // ── 输入区标题 ──
      Text($r('app.string.edit_period_input'))
        .fontSize(SleepyTypography.titleSmall.fontSize)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onSurface)
        .padding({ left: 4, bottom: 6 });

      // ── 每节时长 + 总节数 ──
      Row({ space: 8 }) {
        SmartPeriodNumberField({
          label: getContext(this).resourceManager.getStringSync($r('app.string.edit_period_duration_label')),
          unit: getContext(this).resourceManager.getStringSync($r('app.string.unit_minutes')),
          value: this.config.periodMinutes,
          onValueChange: (v: number): boolean => this.setPeriodMinutes(v),
          isDark: this.isDark
        })
          .layoutWeight(1);
        SmartPeriodNumberField({
          label: getContext(this).resourceManager.getStringSync($r('app.string.edit_period_total_label')),
          unit: getContext(this).resourceManager.getStringSync($r('app.string.unit_periods')),
          value: this.config.totalPeriods,
          onValueChange: (v: number): boolean => this.setTotalPeriods(v),
          isDark: this.isDark
        })
          .layoutWeight(1);
      }
      .width('100%')
      .margin({ bottom: 6 });

      // ── 第一节开始时间 (弹窗式, Android TimePickerField 禁手输) ──
      Row() {
        Text($r('app.string.edit_period_first_start'))
          .fontSize(13)
          .fontColor(this.palette().onSurfaceVariant)
          .width(80);
        Text(this.config.startTime)
          .fontSize(13)
          .fontColor(this.palette().onSurface)
          .textAlign(TextAlign.Center)
          .width(80)
          .height(32)
          .borderRadius(8)
          .backgroundColor(this.palette().surfaceContainerHighest)
          .onClick(() => { this.openStartTimePicker(); });
      }
      .width('100%')
      .margin({ bottom: 4 });

      // ── 内联校验错误行 (kt:151: rejectedChange ?: validationError) ──
      if (this.currentError() !== null) {
        Text(this.errorMessage(this.currentError() as number))
          .fontSize(14)
          .fontColor(this.palette().error)
          .width('100%')
          .padding({ left: 4, right: 4, top: 8, bottom: 8 });
      }

      // ── 添加课时 chips (kt:161-179) ──
      Row({ space: 8 }) {
        this.AddBreakChipBuilder(getContext(this).resourceManager.getStringSync($r('app.string.short_duration')), this.palette().tertiary, () => {
          this.addDuration(false);
        });
        this.AddBreakChipBuilder(getContext(this).resourceManager.getStringSync($r('app.string.long_duration')), this.palette().primary, () => {
          this.addDuration(true);
        });
      }
      .width('100%')
      .margin({ bottom: 12 });

      // ── Duration 分组区 (kt:182-222: slotCount=N, label=N) ──
      if (this.config.durations.length > 0) {
        Text($r('app.string.duration_assign_hint'))
          .fontSize(SleepyTypography.titleSmall.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onSurface)
          .padding({ left: 4, bottom: 6 });

        ForEach(this.config.durations, (d: DurationOption, groupIdx: number) => {
          this.AssignmentGroupSectionBuilder(false, groupIdx);
        }, (d: DurationOption, idx: number) => `dur-${idx}-${d.minutes}-${d.isLong}`);
      }

      // ── 添加 break 按钮 ──
      Row({ space: 8 }) {
        this.AddBreakChipBuilder(getContext(this).resourceManager.getStringSync($r('app.string.short_break')), this.palette().tertiary, () => {
          this.addBreak(false);
        });
        this.AddBreakChipBuilder(getContext(this).resourceManager.getStringSync($r('app.string.long_break')), this.palette().primary, () => {
          this.addBreak(true);
        });
      }
      .width('100%')
      .margin({ bottom: 12 });

      // ── Break 分组区 ──
      if (this.config.breaks.length > 0) {
        Text($r('app.string.break_assign_hint'))
          .fontSize(SleepyTypography.titleSmall.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onSurface)
          .padding({ left: 4, bottom: 6 });

        ForEach(this.config.breaks, (br: BreakOption, groupIdx: number) => {
          this.AssignmentGroupSectionBuilder(true, groupIdx);
        }, (br: BreakOption, _idx: number) => `brk-${br.minutes}-${br.isLong}-${br.label ?? 'none'}`);
      }

      // ── 预览 ──
      Blank().height(16);
      Text($r('app.string.preview'))
        .fontSize(SleepyTypography.titleSmall.fontSize)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onSurface)
        .padding({ left: 4, bottom: 6 });

      this.PreviewListBuilder();
    }
    .width('100%')
    .onAreaChange((_oldArea: Area, newArea: Area) => { this.editorWidth = newArea.width as number; });
  }

  /** 共享分组节: header + 网格 (kt:379-483) */
  @Builder
  AssignmentGroupSectionBuilder(isBreak: boolean, groupIdx: number) {
    Column() {
      this.GroupHeaderBuilder(isBreak, groupIdx);
      this.AssignmentGridBuilder(isBreak, groupIdx, this.slotCountFor(isBreak));
    }
    .width('100%')
    .borderRadius(14)
    .backgroundColor(this.palette().surfaceContainerLow)
    .padding(12)
    .margin({ top: 6, bottom: 6 });
  }

  /** 分组头: 颜色圆点 + 名称 + 分钟数字段 + 删除 (kt:402-439) */
  @Builder
  GroupHeaderBuilder(isBreak: boolean, groupIdx: number) {
    Row({ space: 8 }) {
      Circle({ width: 10, height: 10 })
        .fill(this.groupColorAt(isBreak, groupIdx));
      Text(this.headerTextAt(isBreak, groupIdx))
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onSurface)
        .layoutWeight(1);
      SmartPeriodNumberField({
        label: '',
        unit: getContext(this).resourceManager.getStringSync($r('app.string.unit_minutes')),
        value: this.groupMinutesAt(isBreak, groupIdx),
        onValueChange: (v: number): boolean => this.setGroupMinutes(isBreak, groupIdx, v),
        isDark: this.isDark
      });
      Image($r('app.media.ic_close'))
        .width(18).height(18)
        .fillColor(this.palette().onSurfaceVariant)
        .onClick(() => {
          if (isBreak) {
            this.removeBreak(groupIdx);
          } else {
            this.removeDuration(groupIdx);
          }
        });
    }
    .width('100%')
    .margin({ bottom: 8 });
  }

  /** 位置卡片网格: Grid 原生控件, 列数按宽自适应 (kt:441-481) */
  @Builder
  AssignmentGridBuilder(isBreak: boolean, groupIdx: number, slotCount: number) {
    if (slotCount > 0) {
      Grid() {
        ForEach(this.slotIndexes(slotCount), (posIdx: number) => {
          GridItem() {
            Text(this.slotLabel(isBreak, posIdx))
              .fontSize(12)
              .fontColor(this.isAssigned(isBreak, posIdx, groupIdx)
                ? this.palette().onPrimary : this.palette().onSurfaceVariant)
              .fontWeight(this.isAssigned(isBreak, posIdx, groupIdx)
                ? FontWeight.Bold : FontWeight.Normal)
              .textAlign(TextAlign.Center)
              .height(36)
              .borderRadius(10)
              .backgroundColor(this.isAssigned(isBreak, posIdx, groupIdx)
                ? this.groupColorAt(isBreak, groupIdx)
                : this.palette().surfaceContainerHigh)
              .onClick(() => {
                if (isBreak) {
                  this.toggleTransitionAssignment(posIdx, groupIdx);
                } else {
                  this.togglePeriodAssignment(posIdx, groupIdx);
                }
              });
          }
        }, (posIdx: number): string => `${isBreak ? 'brk' : 'dur'}-${groupIdx}-${posIdx}`);
      }
      .columnsTemplate(this.gridTemplate())
      .columnsGap(GRID_GAP)
      .rowsGap(GRID_GAP)
      .width('100%');
    } else {
      Text(isBreak
        ? getContext(this).resourceManager.getStringSync($r('app.string.break_min_two_periods'))
        : getContext(this).resourceManager.getStringSync($r('app.string.duration_min_one_period')))
        .fontSize(12)
        .fontColor(this.palette().onSurfaceVariant)
        .padding({ top: 4, bottom: 4 });
    }
  }

  /** 卡片选中态 (kt:456) */
  private isAssigned(isBreak: boolean, posIdx: number, groupIdx: number): boolean {
    const assigns: Array<number | null> = isBreak
      ? this.config.effectiveAssignments()
      : this.config.effectivePeriodAssignments();
    const a: number | null = assigns[posIdx];
    return a !== null && a !== undefined && a === groupIdx;
  }

  @Builder
  PreviewListBuilder() {
    if (this.config.derive().length === 0) {
      Text(getContext(this).resourceManager.getStringSync($r('app.string.empty_placeholder')))
        .fontSize(12)
        .fontColor(this.palette().onSurfaceVariant)
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding(12);
    } else {
      Column({ space: 2 }) {
        ForEach(this.config.derive(), (slot: TimeSlotRow, i: number) => {
          this.PreviewRowBuilder(slot, i);
        }, (slot: TimeSlotRow) => slot.node.toString());
      }
      .width('100%')
      .borderRadius(14)
      .backgroundColor(this.palette().surfaceContainerLow)
      .padding(12);
    }
  }

  @Builder
  PreviewRowBuilder(slot: TimeSlotRow, i: number) {
    Column() {
      Text(getContext(this).resourceManager.getStringSync(
        $r('app.string.period_time_range', slot.node, slot.start, slot.end)) + this.durationSuffix(i))
        .fontSize(12)
        .fontColor(this.palette().onSurface);

      if (i < this.config.effectiveTransitionMinutes().length) {
        Text(this.transitionText(i))
          .fontSize(12)
          .fontColor(this.palette().onSurfaceVariant)
          .fontWeight(this.transitionWeight(i));
      }
    }
  }

  /** 行尾课时后缀 " · N 分钟 短/长课时" (kt:543-550) */
  private durationSuffix(i: number): string {
    const assigns: Array<number | null> = this.config.effectivePeriodAssignments();
    const idx: number | null = assigns[i];
    if (idx === null || idx === undefined || idx < 0 || idx >= this.config.durations.length) {
      return '';
    }
    const rm = getContext(this).resourceManager;
    const mins: number = this.config.effectivePeriodMinutes()[i];
    const label: string = this.config.durations[idx].isLong
      ? rm.getStringSync($r('app.string.long_duration'))
      : rm.getStringSync($r('app.string.short_duration'));
    return ' · ' + rm.getStringSync($r('app.string.duration_period_n', mins, label));
  }

  /** 课间预览行 (kt:556-573): 0 → break_continuous_0; 否则 break_continuous_n(分钟, 长短课间) */
  private transitionText(i: number): string {
    const rm = getContext(this).resourceManager;
    const mins: number = this.config.effectiveTransitionMinutes()[i];
    if (mins === 0) {
      return rm.getStringSync($r('app.string.break_continuous_0'));
    }
    const assignIdx: number | null = this.config.effectiveAssignments()[i];
    const isLong: boolean = assignIdx !== null && assignIdx !== undefined &&
      assignIdx >= 0 && assignIdx < this.config.breaks.length &&
      this.config.breaks[assignIdx].isLong;
    const label: string = isLong ? rm.getStringSync($r('app.string.long_break'))
      : rm.getStringSync($r('app.string.short_break'));
    return rm.getStringSync($r('app.string.break_continuous_n', mins, label));
  }

  /** 课间行字重: >0 分钟 Medium (kt:571) */
  private transitionWeight(i: number): FontWeight {
    return this.config.effectiveTransitionMinutes()[i] > 0
      ? FontWeight.Medium : FontWeight.Normal;
  }

  @Builder
  AddBreakChipBuilder(label: string, color: string, onAdd: () => void) {
    Row({ space: 4 }) {
      Image($r('app.media.ic_add_circle'))
        .width(16).height(16)
        .fillColor(color);
      Text($r('app.string.add_label', label))
        .fontSize(13)
        .fontColor(color);
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .borderRadius(20)
    .backgroundColor(color + '19')
    .layoutWeight(1)
    .onClick(onAdd);
  }
}

/**
 * 把智慧节次编辑器生成的 rows 转化为结果供调用方使用
 */
export function smartConfigToRows(config: SmartPeriodConfig): TimeSlotRow[] {
  return config.derive();
}

/**
 * SmartPeriodNumberField — kt:579-636 NumberField 的 ArkTS 等价物。
 * 纯数字最长 4 位; 非法输入或被闸门拒绝时恢复旧文本 (kt:588-593)。
 * value 外部驱动; text 为本地镜像, value 变化时同步 (Kotlin remember(value) 等价)。
 * 布局: 容器自适内容; 顶层两字段由调用点 .layoutWeight(1) 撑半宽, 分组头内自适内容。
 */
@Component
struct SmartPeriodNumberField {
  @Prop @Watch('syncText') value: number = 0;
  @Prop label: string = '';
  @Prop unit: string = '';
  onValueChange?: (v: number) => boolean;
  @Prop isDark: boolean = false;
  @State text: string = '0';

  aboutToAppear(): void {
    this.syncText();
  }

  private syncText(): void {
    this.text = String(this.value);
  }

  private palette(): WakeUpColorScheme {
    return colors(this.isDark);
  }

  /** kt:579-636 输入验收: 纯数字最长 4 位, 回调返回 true 才接受, 否则恢复旧文本 */
  private accept(newText: string): void {
    const isDigits: boolean = /^[0-9]{1,4}$/.test(newText);
    if (!isDigits) {
      this.restoreLater();
      return;
    }
    const n: number = parseInt(newText, 10);
    if (Number.isNaN(n)) {
      this.restoreLater();
      return;
    }
    if (this.onValueChange) {
      if (this.onValueChange(n)) {
        this.text = newText;
        return;
      }
      this.restoreLater();
      return;
    }
    this.text = newText;
  }

  /** 非法/拒绝 → 下一帧恢复外部 value 文本 (kt:588-593) */
  private restoreLater(): void {
    setTimeout(() => {
      this.text = String(this.value);
    }, 0);
  }

  build() {
    Column() {
      if (this.label) {
        Text(this.label)
          .fontSize(11)
          .fontColor(this.palette().onSurfaceVariant)
          .padding({ left: 4, bottom: 2 });
      }
      Row() {
        TextInput({ text: this.text })
          .type(InputType.Number)
          .maxLength(4)
          .fontSize(14)
          .fontColor(this.palette().onSurface)
          .backgroundColor(Color.Transparent)
          .width(52)
          .onChange((v: string) => { this.accept(v); });
        Text(this.unit)
          .fontSize(11)
          .fontColor(this.palette().onSurfaceVariant)
          .margin({ left: 4 });
      }
      .alignItems(VerticalAlign.Center)
    }
    .borderRadius(12)
    .backgroundColor(this.palette().surfaceContainerHighest)
    .padding({ left: 12, right: 12, top: 8, bottom: 8 });
  }
}

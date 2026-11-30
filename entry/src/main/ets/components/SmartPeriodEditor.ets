/**
 * SmartPeriodEditor — 智慧节次编辑器（自动模式）
 * 1:1 翻译 SmartPeriodEditor.kt (445 lines)
 *
 * 保留全部逻辑：
 *   - BreakOption 管理（添加/删除/修改分钟数）
 *   - transition assignment 分配（同组多选 / 跨组互斥）
 *   - NumberField / 时间输入
 *   - PreviewList 预览
 *   - smartConfigToRows 导出函数
 *
 * ArkTS 说明：ArkUI 的 build()/@Builder 体内只允许 UI 语法，
 * 不能写 const 声明 —— 取色/派生值一律走私有方法。
 */

import { SmartPeriodConfig, BreakOption, TimeSlotRow } from '../model/ScheduleData';
import { WakeUpColorScheme, SleepyTypography, colors } from '../theme/Theme';

@Component
export struct SmartPeriodEditor {
  @Link config: SmartPeriodConfig;
  onConfigChange?: (config: SmartPeriodConfig) => void;
  @Prop isDark: boolean = false;

  private notify(): void {
    if (this.onConfigChange) this.onConfigChange(this.config);
  }

  /** 当前主题色 */
  private palette(): WakeUpColorScheme {
    return colors(this.isDark);
  }

  /** transition 数量 = 总节数 - 1 */
  private transitionCount(): number {
    return Math.max(0, this.config.totalPeriods - 1);
  }

  /** 位置卡片网格的列数 */
  private cardsPerRow(): number {
    return 8;
  }

  /** 网格总行数 */
  private gridRows(): number {
    return Math.ceil(this.transitionCount() / this.cardsPerRow());
  }

  /** 行索引数组 — 给 ForEach 用 */
  private rowIndexes(): number[] {
    const out: number[] = [];
    for (let r = 0; r < this.gridRows(); r++) {
      out.push(r);
    }
    return out;
  }

  /** 列索引数组 — 给 ForEach 用 */
  private colIndexes(): number[] {
    const out: number[] = [];
    for (let c = 0; c < this.cardsPerRow(); c++) {
      out.push(c);
    }
    return out;
  }

  /** 某 break 组的分组色 */
  private groupColorOf(breakOption: BreakOption): string {
    const palette = this.palette();
    return breakOption.isLong ? palette.primary : palette.tertiary;
  }

  // ── break 分钟数增减 ──
  private adjustBreakMinutes(groupIdx: number, delta: number): void {
    const newBreaks = this.config.breaks.map((b: BreakOption, i: number): BreakOption => {
      if (i !== groupIdx) {
        return b;
      }
      return new BreakOption({
        minutes: Math.max(0, b.minutes + delta),
        isLong: b.isLong,
        label: b.label
      });
    });
    this.config.breaks = newBreaks;
    this.notify();
  }

  /** 删除某个 break 组 — 同时顺延 transition assignment 索引 */
  private removeBreak(groupIdx: number): void {
    const assigns = this.config.effectiveAssignments();
    const newBreaks = this.config.breaks.filter((_b: BreakOption, i: number): boolean => i !== groupIdx);
    const newAssigns = assigns.map((a: number | null): number | null => {
      if (a === null) {
        return null;
      }
      if (a === groupIdx) {
        return null;
      }
      return a > groupIdx ? a - 1 : a;
    });
    this.config.breaks = newBreaks;
    this.config.transitionAssignments = newAssigns;
    this.notify();
  }

  /** 切换某 transition 归属的 break 组 */
  private toggleAssignment(posIdx: number, groupIdx: number): void {
    const assigns = this.config.effectiveAssignments();
    const newAssigns = assigns.slice();
    const cur = newAssigns[posIdx];
    newAssigns[posIdx] = cur === groupIdx ? null : groupIdx;
    this.config.transitionAssignments = newAssigns;
    this.notify();
  }

  /** 添加小课间 / 大课间 */
  private addBreak(isLong: boolean): void {
    const newBreaks = this.config.breaks.concat([
      new BreakOption({ minutes: isLong ? 30 : 10, isLong: isLong })
    ]);
    this.config.breaks = newBreaks;
    this.notify();
  }

  /** 每节时长增减 */
  private adjustPeriodMinutes(delta: number): void {
    this.config.periodMinutes = Math.max(1, this.config.periodMinutes + delta);
    this.notify();
  }

  /** 总节数增减 */
  private adjustTotalPeriods(delta: number): void {
    this.config.totalPeriods = Math.max(1, this.config.totalPeriods + delta);
    this.notify();
  }

  /** 第一节开始时间变更 */
  private setStartTime(value: string): void {
    this.config.startTime = value;
    this.notify();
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
        this.NumberFieldBuilder(getContext(this).resourceManager.getStringSync($r('app.string.edit_period_duration_label')), getContext(this).resourceManager.getStringSync($r('app.string.unit_minutes')), this.config.periodMinutes, (v: number) => {
          this.config.periodMinutes = Math.max(1, v);
          this.notify();
        });
        this.NumberFieldBuilder(getContext(this).resourceManager.getStringSync($r('app.string.edit_period_total_label')), getContext(this).resourceManager.getStringSync($r('app.string.unit_periods')), this.config.totalPeriods, (v: number) => {
          this.config.totalPeriods = Math.max(1, v);
          this.notify();
        });
      }
      .width('100%')
      .margin({ bottom: 6 });

      // ── 第一节开始时间 ──
      Row() {
        Text($r('app.string.edit_period_first_start'))
          .fontSize(13)
          .fontColor(this.palette().onSurfaceVariant)
          .width(80);
        TextInput({ text: this.config.startTime, placeholder: '08:00' })
          .width(80)
          .fontSize(13)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.palette().surfaceContainerHighest)
          .borderRadius(8)
          .onChange((v: string) => {
            this.setStartTime(v);
          });
      }
      .width('100%')
      .margin({ bottom: 12 });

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
          this.BreakGroupSectionBuilder(br, groupIdx);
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
    .width('100%');
  }

  @Builder
  BreakGroupSectionBuilder(breakOption: BreakOption, groupIdx: number) {
    Column() {
      // Header: 颜色指示 + 名称 + 分钟数 + 删除
      Row() {
        // 颜色圆点
        Circle({ width: 10, height: 10 })
          .fill(this.groupColorOf(breakOption));
        Blank().width(8);

        Text(breakOption.displayLabel(groupIdx))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onSurface)
          .layoutWeight(1);

        // 分钟数增减
        Row() {
          Image($r('sys.symbol.minus'))
            .width(14).height(14)
            .fillColor(this.palette().onSurfaceVariant)
            .onClick(() => { this.adjustBreakMinutes(groupIdx, -5); });

          Text(`${breakOption.minutes}`)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().onSurface)
            .margin({ left: 4, right: 4 });

          Image($r('sys.symbol.plus'))
            .width(14).height(14)
            .fillColor(this.palette().onSurfaceVariant)
            .onClick(() => { this.adjustBreakMinutes(groupIdx, 5); });

          Text(getContext(this).resourceManager.getStringSync($r('app.string.unit_minutes')))
            .fontSize(11)
            .fontColor(this.palette().onSurfaceVariant)
            .margin({ left: 2 });
        }

        // 删除按钮
        Image($r('sys.symbol.xmark'))
          .width(18).height(18)
          .fillColor(this.palette().onSurfaceVariant)
          .margin({ left: 4 })
          .onClick(() => { this.removeBreak(groupIdx); });
      }
      .width('100%')
      .margin({ bottom: 8 });

      // 位置卡片网格
      if (this.transitionCount() > 0) {
        Column({ space: 6 }) {
          ForEach(this.rowIndexes(), (r: number) => {
            Row({ space: 6 }) {
              ForEach(this.colIndexes(), (c: number) => {
                this.PositionCardBuilder(r, c, groupIdx);
              }, (c: number) => `pos_${r}_${c}`);
            }
          }, (r: number) => `row_${r}`);
        }
      } else {
        Text($r('app.string.break_min_two_periods'))
          .fontSize(12)
          .fontColor(this.palette().onSurfaceVariant)
          .padding({ top: 4, bottom: 4 });
      }
    }
    .width('100%')
    .borderRadius(14)
    .backgroundColor(this.palette().surfaceContainerLow)
    .padding(12)
    .margin({ top: 6, bottom: 6 });
  }

  @Builder
  PositionCardBuilder(r: number, c: number, groupIdx: number) {
    if (r * this.cardsPerRow() + c >= this.transitionCount()) {
      Blank().layoutWeight(1);
    } else {
      this.PositionCardInnerBuilder(r * this.cardsPerRow() + c, groupIdx);
    }
  }

  @Builder
  PositionCardInnerBuilder(posIdx: number, groupIdx: number) {
    Text(`${posIdx + 1}.5`)
      .fontSize(12)
      .fontColor(this.isAssigned(posIdx, groupIdx) ? this.palette().onPrimary : this.palette().onSurfaceVariant)
      .fontWeight(this.isAssigned(posIdx, groupIdx) ? FontWeight.Bold : FontWeight.Normal)
      .textAlign(TextAlign.Center)
      .height(36)
      .borderRadius(10)
      .backgroundColor(this.isAssigned(posIdx, groupIdx)
        ? this.groupColorOf(this.config.breaks[groupIdx])
        : this.palette().surfaceContainerHigh)
      .layoutWeight(1)
      .onClick(() => { this.toggleAssignment(posIdx, groupIdx); });
  }

  private isAssigned(posIdx: number, groupIdx: number): boolean {
    const assigns = this.config.effectiveAssignments();
    return assigns[posIdx] === groupIdx;
  }

  @Builder
  PreviewListBuilder() {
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

  @Builder
  PreviewRowBuilder(slot: TimeSlotRow, i: number) {
    Column() {
      Text($r('app.string.period_time_range', slot.node, slot.start, slot.end))
        .fontSize(12)
        .fontColor(this.palette().onSurface);

      if (i < this.config.effectiveTransitionMinutes().length) {
        this.PreviewTransitionBuilder(i);
      }
    }
  }

  @Builder
  PreviewTransitionBuilder(i: number) {
    Text(this.transitionLabel(i))
      .fontSize(12)
      .fontColor(this.palette().onSurfaceVariant)
      .fontWeight(FontWeight.Medium);
  }

  /** 课间预览文案 — "↓ 0 分钟连续" / "↓ N 分钟大课间" */
  private transitionLabel(i: number): string {
    const transMins = this.config.effectiveTransitionMinutes();
    const mins = transMins[i];
    if (mins === 0) {
      return getContext(this).resourceManager.getStringSync($r('app.string.break_continuous_0'));
    }
    const assignIdx = this.config.effectiveAssignments()[i];
    const isLong = assignIdx !== null && assignIdx !== undefined &&
      assignIdx < this.config.breaks.length &&
      this.config.breaks[assignIdx].isLong;
    return getContext(this).resourceManager.getStringSync($r('app.string.cmp_transition_prefix', mins))
      + (isLong ? getContext(this).resourceManager.getStringSync($r('app.string.long_break'))
        : getContext(this).resourceManager.getStringSync($r('app.string.short_break')));
  }

  @Builder
  NumberFieldBuilder(label: string, unit: string, value: number, onChange: (v: number) => void) {
    Column() {
      if (label) {
        Text(label)
          .fontSize(11)
          .fontColor(this.palette().onSurfaceVariant);
      }
      Row() {
        Image($r('sys.symbol.minus'))
          .width(16).height(16)
          .fillColor(this.palette().onSurfaceVariant)
          .onClick(() => onChange(value - 1));
        Text(`${value}`)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().onSurface)
          .margin({ left: 4, right: 4 });
        Image($r('sys.symbol.plus'))
          .width(16).height(16)
          .fillColor(this.palette().onSurfaceVariant)
          .onClick(() => onChange(value + 1));
        Text(unit)
          .fontSize(11)
          .fontColor(this.palette().onSurfaceVariant)
          .margin({ left: 2 });
      }
    }
    .borderRadius(12)
    .backgroundColor(this.palette().surfaceContainerHighest)
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .layoutWeight(1);
  }

  @Builder
  AddBreakChipBuilder(label: string, color: string, onAdd: () => void) {
    Row({ space: 4 }) {
      Image($r('sys.symbol.plus_circle'))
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

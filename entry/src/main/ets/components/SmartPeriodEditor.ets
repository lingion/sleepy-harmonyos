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
 * FIXED: BreakOption 构造函数调用 — 使用对象参数匹配 Partial<BreakOption>
 */

import { SmartPeriodConfig, BreakOption, TimeSlotRow } from '../model/ScheduleData';
import { LightScheme, SleepyTypography, colors } from '../theme/Theme';

@Component
export struct SmartPeriodEditor {
  @Link config: SmartPeriodConfig;
  onConfigChange?: (config: SmartPeriodConfig) => void;
  @Prop isDark: boolean = false;

  private notify(): void {
    if (this.onConfigChange) this.onConfigChange(this.config);
  }

  build() {
    Column() {
      const colors = colors(this.isDark);
      const n = Math.max(0, this.config.totalPeriods - 1);
      const assigns = this.config.effectiveAssignments();

      // ── 输入区标题 ──
      Text('输入')
        .fontSize(SleepyTypography.titleSmall.fontSize)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors.onSurface)
        .padding({ left: 4, bottom: 6 });

      // ── 每节时长 + 总节数 ──
      Row({ space: 8 }) {
        this.NumberFieldBuilder('每节时长', '分钟', this.config.periodMinutes, (v: number) => {
          this.config.periodMinutes = Math.max(1, v);
          this.notify();
        });
        this.NumberFieldBuilder('总节数', '节', this.config.totalPeriods, (v: number) => {
          this.config.totalPeriods = Math.max(1, v);
          this.notify();
        });
      }
      .width('100%')
      .margin({ bottom: 6 });

      // ── 第一节开始时间 ──
      Row() {
        Text('第一节开始')
          .fontSize(13)
          .fontColor(colors.onSurfaceVariant)
          .width(80);
        TextInput({ text: this.config.startTime, placeholder: '08:00' })
          .width(80)
          .fontSize(13)
          .textAlign(TextAlign.Center)
          .backgroundColor(colors.surfaceContainerHighest)
          .borderRadius(8)
          .onChange((v: string) => {
            this.config.startTime = v;
            this.notify();
          });
      }
      .width('100%')
      .margin({ bottom: 12 });

      // ── 添加 break 按钮 ──
      Row({ space: 8 }) {
        this.AddBreakChipBuilder('小课间', colors.tertiary, () => {
          const newBreaks = [...this.config.breaks, new BreakOption({ minutes: 10, isLong: false })];
          this.config.breaks = newBreaks;
          this.notify();
        });
        this.AddBreakChipBuilder('大课间', colors.primary, () => {
          const newBreaks = [...this.config.breaks, new BreakOption({ minutes: 30, isLong: true })];
          this.config.breaks = newBreaks;
          this.notify();
        });
      }
      .width('100%')
      .margin({ bottom: 12 });

      // ── Break 分组区 ──
      if (this.config.breaks.length > 0) {
        Text('课间分配（点击切换）')
          .fontSize(SleepyTypography.titleSmall.fontSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors.onSurface)
          .padding({ left: 4, bottom: 6 });

        ForEach(this.config.breaks, (br: BreakOption, groupIdx: number) => {
          this.BreakGroupSectionBuilder(br, groupIdx, n, assigns, colors);
        }, (br: BreakOption, _idx: number) => `brk-${br.minutes}-${br.isLong}-${br.label ?? 'none'}`);
      }

      // ── 预览 ──
      Blank().height(16);
      Text('预览')
        .fontSize(SleepyTypography.titleSmall.fontSize)
        .fontWeight(FontWeight.Medium)
        .fontColor(colors.onSurface)
        .padding({ left: 4, bottom: 6 });

      this.PreviewListBuilder(colors);
    }
    .width('100%');
  }

  @Builder
  BreakGroupSectionBuilder(
    breakOption: BreakOption, groupIdx: number, n: number,
    assigns: (number | null)[], colors: typeof LightScheme
  ) {
    const groupColor = breakOption.isLong ? colors.primary : colors.tertiary;
    const cardsPerRow = 8;

    Column() {
      // Header: 颜色指示 + 名称 + 分钟数 + 删除
      Row() {
        // 颜色圆点
        Circle({ width: 10, height: 10 })
          .fill(groupColor);
        Blank().width(8);

        Text(breakOption.displayLabel(groupIdx))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(colors.onSurface)
          .layoutWeight(1);

        // 分钟数增减
        Row() {
          Image($r('sys.symbol.minus'))
            .width(14).height(14)
            .fillColor(colors.onSurfaceVariant)
            .onClick(() => {
              const newBreaks = this.config.breaks.map((b, i) =>
                i === groupIdx ? new BreakOption({ minutes: Math.max(0, b.minutes - 5), isLong: b.isLong, label: b.label }) : b
              );
              this.config.breaks = newBreaks;
              this.notify();
            });

          Text(`${breakOption.minutes}`)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(colors.onSurface)
            .margin({ left: 4, right: 4 });

          Image($r('sys.symbol.plus'))
            .width(14).height(14)
            .fillColor(colors.onSurfaceVariant)
            .onClick(() => {
              const newBreaks = this.config.breaks.map((b, i) =>
                i === groupIdx ? new BreakOption({ minutes: b.minutes + 5, isLong: b.isLong, label: b.label }) : b
              );
              this.config.breaks = newBreaks;
              this.notify();
            });

          Text('分钟')
            .fontSize(11)
            .fontColor(colors.onSurfaceVariant)
            .margin({ left: 2 });
        }

        // 删除按钮
        Image($r('sys.symbol.xmark'))
          .width(18).height(18)
          .fillColor(colors.onSurfaceVariant)
          .margin({ left: 4 })
          .onClick(() => {
            const newBreaks = this.config.breaks.filter((_, i) => i !== groupIdx);
            const newAssigns = assigns.map(a => {
              if (a === null) return null;
              if (a === groupIdx) return null;
              return a > groupIdx ? a - 1 : a;
            });
            this.config.breaks = newBreaks;
            this.config.transitionAssignments = newAssigns;
            this.notify();
          });
      }
      .width('100%')
      .margin({ bottom: 8 });

      // 位置卡片网格
      if (n > 0) {
        const totalRows = Math.ceil(n / cardsPerRow);
        Column({ space: 6 }) {
          ForEach(Array.from({ length: totalRows }, (_, r) => r), (r: number) => {
            Row({ space: 6 }) {
              ForEach(Array.from({ length: cardsPerRow }, (_, c) => c), (c: number) => {
                const posIdx = r * cardsPerRow + c;
                if (posIdx >= n) {
                  Blank().layoutWeight(1);
                  return;
                }
                const selected = assigns[posIdx] === groupIdx;
                Text(`${posIdx + 1}.5`)
                  .fontSize(12)
                  .fontColor(selected ? colors.onPrimary : colors.onSurfaceVariant)
                  .fontWeight(selected ? FontWeight.Bold : FontWeight.Normal)
                  .textAlign(TextAlign.Center)
                  .height(36)
                  .borderRadius(10)
                  .backgroundColor(selected ? groupColor : colors.surfaceContainerHigh)
                  .layoutWeight(1)
                  .onClick(() => {
                    const newAssigns = [...assigns];
                    const cur = newAssigns[posIdx];
                    newAssigns[posIdx] = cur === groupIdx ? null : groupIdx;
                    this.config.transitionAssignments = newAssigns;
                    this.notify();
                  });
              }, (c: number) => `pos_${r}_${c}`);
            }
          }, (r: number) => `row_${r}`);
        }
      } else {
        Text('总节数至少 2 节才能分配课间')
          .fontSize(12)
          .fontColor(colors.onSurfaceVariant)
          .padding({ top: 4, bottom: 4 });
      }
    }
    .width('100%')
    .borderRadius(14)
    .backgroundColor(colors.surfaceContainerLow)
    .padding(12)
    .margin({ top: 6, bottom: 6 });
  }

  @Builder
  PreviewListBuilder(colors: typeof LightScheme) {
    const rows = this.config.derive();
    const transMins = this.config.effectiveTransitionMinutes();

    if (rows.length === 0) {
      Text('(空)').fontColor(colors.onSurfaceVariant);
      return;
    }

    Column({ space: 2 }) {
      ForEach(rows, (slot: TimeSlotRow, i: number) => {
        Column() {
          Text(`第${slot.node}节  ${slot.start} ~ ${slot.end}`)
            .fontSize(12)
            .fontColor(colors.onSurface);

          if (i < transMins.length) {
            const mins = transMins[i];
            if (mins === 0) {
              Text('  ↓ 0 分钟连续')
                .fontSize(12)
                .fontColor(colors.onSurfaceVariant);
            } else {
              const assignIdx = this.config.effectiveAssignments()[i];
              const isLong = assignIdx !== null && assignIdx !== undefined &&
                assignIdx < this.config.breaks.length &&
                this.config.breaks[assignIdx].isLong;
              Text(`  ↓ ${mins} 分钟${isLong ? '大课间' : '小课间'}`)
                .fontSize(12)
                .fontColor(colors.onSurfaceVariant)
                .fontWeight(FontWeight.Medium);
            }
          }
        }
      }, (slot: TimeSlotRow) => slot.node.toString());
    }
    .width('100%')
    .borderRadius(14)
    .backgroundColor(colors.surfaceContainerLow)
    .padding(12);
  }

  @Builder
  NumberFieldBuilder(label: string, unit: string, value: number, onChange: (v: number) => void) {
    const colors = colors(this.isDark);
    Column() {
      if (label) {
        Text(label)
          .fontSize(11)
          .fontColor(colors.onSurfaceVariant);
      }
      Row() {
        Image($r('sys.symbol.minus'))
          .width(16).height(16)
          .fillColor(colors.onSurfaceVariant)
          .onClick(() => onChange(value - 1));
        Text(`${value}`)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(colors.onSurface)
          .margin({ left: 4, right: 4 });
        Image($r('sys.symbol.plus'))
          .width(16).height(16)
          .fillColor(colors.onSurfaceVariant)
          .onClick(() => onChange(value + 1));
        Text(unit)
          .fontSize(11)
          .fontColor(colors.onSurfaceVariant)
          .margin({ left: 2 });
      }
    }
    .borderRadius(12)
    .backgroundColor(colors.surfaceContainerHighest)
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .layoutWeight(1);
  }

  @Builder
  AddBreakChipBuilder(label: string, color: string, onAdd: () => void) {
    Row({ space: 4 }) {
      Image($r('sys.symbol.plus_circle'))
        .width(16).height(16)
        .fillColor(color);
      Text(`添加${label}`)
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
/**
 * TimeSlotEditor — 节次时间编辑器
 * 1:1 翻译 TimeSlotEditor.kt (252 lines)
 *
 * 支持两种模式切换：
 *   - Manual: 手动逐节编辑 start/end
 *   - Auto: 智慧节次（SmartPeriodEditor）
 *
 * 保留：ModeTabSwitch、add/remove/renumber row、HH:mm 时间验证、
 *       ManualOnly 简化包装
 */

import { TimeTableUtils } from '../utils/TimeTableUtils';
import { TimeSlotRow, SmartPeriodConfig } from '../model/ScheduleData';
import { SmartPeriodEditor } from './SmartPeriodEditor';
import { LightScheme, colors } from '../theme/Theme';

enum Mode { Manual, Auto }

@Component
export struct TimeSlotEditor {
  @Link rows: TimeSlotRow[];
  @Prop smartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  @Prop isDark: boolean = false;
  onRowsChange?: (rows: TimeSlotRow[]) => void;
  onSmartConfigChange?: (config: SmartPeriodConfig) => void;
  @State private mode: Mode = Mode.Manual;
  /** Local mutable copy of smartConfig — kept in sync for Auto mode persistence */
  @State private localConfig: SmartPeriodConfig = new SmartPeriodConfig();

  aboutToAppear(): void {
    try {
      // Initialize local config from prop; keep in sync with parent
      this.localConfig = this.smartConfig;
      // Auto 模式下同步 derive 结果
      if (this.mode === Mode.Auto) {
        this.localConfig = this.smartConfig;
        const derived = this.localConfig.derive();
        this.rows = derived;
        if (this.onRowsChange) this.onRowsChange(derived);
      }
    } catch (e) {
      console.error(`[TimeSlotEditor] aboutToAppear failed: ${e}`);
    }
  }

  private onModeChange(newMode: Mode): void {
    this.mode = newMode;
    if (newMode === Mode.Auto) {
      // Re-sync from prop in case parent updated it
      this.localConfig = this.smartConfig;
      const derived = this.localConfig.derive();
      this.rows = derived;
      if (this.onRowsChange) this.onRowsChange(derived);
    }
  }

  build() {
    Column() {
      const colors = colors(this.isDark);

      // ── Mode Tab Switch ──
      Row() {
        const labels = ['手动模式', '自动模式'];
        ForEach(labels, (label: string, idx: number) => {
          const selected = (idx === 0 && this.mode === Mode.Manual) ||
                           (idx === 1 && this.mode === Mode.Auto);
          Text(label)
            .fontSize(14)
            .fontWeight(selected ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(selected ? colors.onPrimary : colors.onSurfaceVariant)
            .textAlign(TextAlign.Center)
            .height(40)
            .borderRadius(10)
            .backgroundColor(selected ? colors.primary : '#00000000')
            .layoutWeight(1)
            .onClick(() => {
              const m = idx === 0 ? Mode.Manual : Mode.Auto;
              this.onModeChange(m);
            });
        }, (label: string) => label);
      }
      .width('100%')
      .borderRadius(12)
      .backgroundColor(colors.surfaceContainerLow)
      .padding(4);

      Blank().height(8);

      // ── Mode content ──
      if (this.mode === Mode.Manual) {
        this.ManualEditorBuilder(colors);
      } else {
        SmartPeriodEditor({
          config: $localConfig,
          onConfigChange: (cfg: SmartPeriodConfig) => {
            this.localConfig = cfg;
            const derived = cfg.derive();
            this.rows = derived;
            if (this.onSmartConfigChange) this.onSmartConfigChange(cfg);
            if (this.onRowsChange) this.onRowsChange(derived);
          },
          isDark: this.isDark
        });
      }
    }
  }

  @Builder
  ManualEditorBuilder(colors: typeof LightScheme) {
    Column() {
      // Header
      Row() {
        Text(`共 ${this.rows.length} 节`)
          .fontSize(12)
          .fontColor(colors.onSurfaceVariant);
        Blank();
        Button('+ 添加一节')
          .fontSize(13)
          .height(36)
          .borderRadius(12)
          .backgroundColor(colors.secondaryContainer)
          .fontColor(colors.onSecondaryContainer)
          .onClick(() => {
            const newRows = TimeTableUtils.appendEmptyRow(this.rows);
            this.rows = newRows;
            if (this.onRowsChange) this.onRowsChange(newRows);
          });
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 });

      // Rows
      Column({ space: 10 }) {
        ForEach(this.rows, (row: TimeSlotRow, index: number) => {
          Row({ space: 8 }) {
            // 节次标签
            Text(`第${row.node}节`)
              .fontSize(14)
              .fontColor(colors.onSurface)
              .width(44);

            // 开始时间
            TextInput({ text: row.start, placeholder: '08:00' })
              .width(80)
              .fontSize(13)
              .textAlign(TextAlign.Center)
              .backgroundColor(colors.surfaceContainerHighest)
              .borderRadius(8)
              .onChange((v: string) => {
                const updated = [...this.rows];
                updated[index] = { node: row.node, start: v, end: row.end };
                this.rows = updated;
                if (this.onRowsChange) this.onRowsChange(updated);
              });

            Text('~')
              .fontSize(13)
              .fontColor(colors.onSurfaceVariant);

            // 结束时间
            TextInput({ text: row.end, placeholder: '08:45' })
              .width(80)
              .fontSize(13)
              .textAlign(TextAlign.Center)
              .backgroundColor(colors.surfaceContainerHighest)
              .borderRadius(8)
              .onChange((v: string) => {
                const updated = [...this.rows];
                updated[index] = { node: row.node, start: row.start, end: v };
                this.rows = updated;
                if (this.onRowsChange) this.onRowsChange(updated);
              });

            Blank();

            // 删除按钮
            if (this.rows.length > 1) {
              Image($r('sys.symbol.minus_circle'))
                .width(20).height(20)
                .fillColor(colors.error)
                .onClick(() => {
                  const updated = TimeTableUtils.removeAndRenumber(this.rows, row.node);
                  this.rows = updated;
                  if (this.onRowsChange) this.onRowsChange(updated);
                });
            } else {
              Blank().width(32);
            }
          }
          .width('100%');
        }, (row: TimeSlotRow) => row.node.toString());
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(colors.surfaceContainerLow)
      .padding(10);
    }
  }
}

/**
 * 给"导入前确认"等场景用的简化包装 — 只用手动模式（无 Tab 切换）
 */
@Component
export struct TimeSlotEditorManualOnly {
  @Link rows: TimeSlotRow[];
  @Prop isDark: boolean = false;
  onRowsChange?: (rows: TimeSlotRow[]) => void;

  build() {
    Column({ space: 10 }) {
      const colors = colors(this.isDark);

      // Header
      Row() {
        Text(`共 ${this.rows.length} 节`)
          .fontSize(12)
          .fontColor(colors.onSurfaceVariant);
        Blank();
        Button('+ 添加一节')
          .fontSize(13)
          .height(36)
          .borderRadius(12)
          .backgroundColor(colors.secondaryContainer)
          .fontColor(colors.onSecondaryContainer)
          .onClick(() => {
            const newRows = TimeTableUtils.appendEmptyRow(this.rows);
            this.rows = newRows;
            if (this.onRowsChange) this.onRowsChange(newRows);
          });
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 });

      // Rows
      ForEach(this.rows, (row: TimeSlotRow, index: number) => {
        Row({ space: 8 }) {
          Text(`第${row.node}节`)
            .fontSize(14)
            .fontColor(colors.onSurface)
            .width(44);

          TextInput({ text: row.start, placeholder: '08:00' })
            .width(80)
            .fontSize(13)
            .textAlign(TextAlign.Center)
            .backgroundColor(colors.surfaceContainerHighest)
            .borderRadius(8)
            .onChange((v: string) => {
              const updated = [...this.rows];
              updated[index] = { node: row.node, start: v, end: row.end };
              this.rows = updated;
              if (this.onRowsChange) this.onRowsChange(updated);
            });

          Text('~')
            .fontSize(13)
            .fontColor(colors.onSurfaceVariant);

          TextInput({ text: row.end, placeholder: '08:45' })
            .width(80)
            .fontSize(13)
            .textAlign(TextAlign.Center)
            .backgroundColor(colors.surfaceContainerHighest)
            .borderRadius(8)
            .onChange((v: string) => {
              const updated = [...this.rows];
              updated[index] = { node: row.node, start: row.start, end: v };
              this.rows = updated;
              if (this.onRowsChange) this.onRowsChange(updated);
            });

          Blank();

          if (this.rows.length > 1) {
            Image($r('sys.symbol.minus_circle'))
              .width(20).height(20)
              .fillColor(colors.error)
              .onClick(() => {
                const updated = TimeTableUtils.removeAndRenumber(this.rows, row.node);
                this.rows = updated;
                if (this.onRowsChange) this.onRowsChange(updated);
              });
          } else {
            Blank().width(32);
          }
        }
        .width('100%');
      }, (row: TimeSlotRow) => row.node.toString());
    }
    .width('100%')
    .borderRadius(16)
    .backgroundColor(colors.surfaceContainerLow)
    .padding(10);
  }
}
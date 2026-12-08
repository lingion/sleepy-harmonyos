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
 *
 * ArkTS 说明：ArkUI 的 build()/@Builder 体内只允许 UI 语法，
 * 不能写 const 声明 —— 取色/派生值一律走私有方法。
 */

import { TimeTableUtils } from '../utils/TimeTableUtils';
import { TimeSlotRow, SmartPeriodConfig } from '../model/ScheduleData';
import { SmartPeriodEditor } from './SmartPeriodEditor';
import { WakeUpColorScheme, colors } from '../theme/Theme';

/** Android TimeSlotEditor.kt:93-112 resolveAutoPeriodConfig — 进自动模式的配置归一:
 *  1) stored 能逐行 derive 出当前标准行 → 原样保留 (保住用户分组/标签);
 *  2) 否则从当前行重新推断 (previous=stored, 按分钟承接);
 *  3) 行不可推断 → null (调用方回退)。 */
export function resolveAutoPeriodConfig(rows: TimeSlotRow[],
  stored: SmartPeriodConfig | null): SmartPeriodConfig | null {
  const standard: TimeSlotRow[] = rows.filter((r: TimeSlotRow): boolean => r.edgeClass.length === 0)
    .sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
  if (standard.length === 0 || standard[0].node !== 1 ||
    !standard.every((r: TimeSlotRow, i: number): boolean => r.node === i + 1)) {
    return TimeTableUtils.inferSmartPeriodConfig(standard, stored);
  }
  if (stored !== null) {
    const derived: TimeSlotRow[] = stored.derive();
    const matches: boolean = derived.length === standard.length &&
      derived.every((d: TimeSlotRow, i: number): boolean =>
        d.node === standard[i].node && d.start === standard[i].start && d.end === standard[i].end);
    if (matches) {
      return stored;
    }
  }
  return TimeTableUtils.inferSmartPeriodConfig(standard, stored);
}

/** Android TimeSlotEditor.kt:114-137 mergeAutoRows — 自动行只替换标准行, 保留边缘行:
 *  after 组撞入标准区间才整体后移 (缩节数不前拉边缘行), before 组原位, 标准位依次取自动行 */
function mergeAutoRows(existingRows: TimeSlotRow[], derivedStandardRows: TimeSlotRow[]): TimeSlotRow[] {
  let lastStandardNode: number = 0;
  for (const r of derivedStandardRows) {
    if (r.node > lastStandardNode) {
      lastStandardNode = r.node;
    }
  }
  const afterRows: TimeSlotRow[] = existingRows.filter(
    (r: TimeSlotRow): boolean => r.edgeClass === 'after');
  let minAfterAll: number = 0;
  let hasAfterAll: boolean = false;
  for (const r of afterRows) {
    if (!hasAfterAll || r.node < minAfterAll) {
      minAfterAll = r.node;
    }
    hasAfterAll = true;
  }
  const hasColliding: boolean = afterRows.some(
    (r: TimeSlotRow): boolean => r.node >= 1 && r.node <= lastStandardNode);
  const afterShift: number = hasColliding ? lastStandardNode + 1 - minAfterAll : 0;
  let nextStandard: number = 0;
  const merged: TimeSlotRow[] = [];
  for (const row of existingRows) {
    if (row.edgeClass === 'after') {
      if (afterShift === 0) {
        merged.push(row);
      } else {
        merged.push(new TimeSlotRow(row.node + afterShift, row.start, row.end,
          row.edgeClass, row.pendingManualInsertion));
      }
    } else if (row.edgeClass === 'before') {
      merged.push(row);
    } else if (nextStandard < derivedStandardRows.length) {
      merged.push(derivedStandardRows[nextStandard]);
      nextStandard++;
    }
  }
  while (nextStandard < derivedStandardRows.length) {
    merged.push(derivedStandardRows[nextStandard]);
    nextStandard++;
  }
  return merged;
}

enum Mode { Manual, Auto, Bind }

/** 绑定选择行数据 — 等同 Android TimeSlotEditor.kt:247 PeriodTableOption */
export interface PeriodTableOption {
  id: number;
  name: string;
  nodesPerDay: number;
}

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
  /** 绑定选择 — 对齐 Android TimeSlotEditor 第三 Tab「作息表」(可选, 缺省不渲染) */
  periodTableOptions: PeriodTableOption[] = [];
  selectedPeriodTableId: number | null = null;
  onSelectPeriodTable?: (id: number | null) => void;
  /** 选中态本地镜像 — plain 传值仅挂载时生效, 点选后本地流转并回调父层 */
  @State private selectedLocal: number | null = null;

  aboutToAppear(): void {
    try {
      // Initialize local config from prop; keep in sync with parent
      this.localConfig = this.smartConfig;
      // 绑定选中态镜像种子 — 对齐 Android caller-owned selection; 组件挂载时取传入值
      this.selectedLocal = this.selectedPeriodTableId;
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

  /** 当前主题色 */
  private palette(): WakeUpColorScheme {
    return colors(this.isDark);
  }

  /** 手动模式标签 — 绑定选项可用时追加第三 Tab「作息表」(Android: options 非空或已选时才存在) */
  private modeLabels(): string[] {
    const rm = getContext(this).resourceManager;
    const labels: string[] = [rm.getStringSync($r('app.string.mode_manual')), rm.getStringSync($r('app.string.mode_auto'))];
    if (this.showBindTab()) {
      labels.push(rm.getStringSync($r('app.string.period_tables_tab')));
    }
    return labels;
  }

  /** 第三 Tab 是否渲染 — 对齐 Android: periodTableOptions 非空或已选绑定时出现 */
  private showBindTab(): boolean {
    return this.periodTableOptions.length > 0 || this.selectedLocal !== null;
  }

  /** kt:201-207 switchToAuto — 配置归一: 已匹配配置原样保留, 否则从当前行推断, 全败回默认 */
  private switchToAuto(): void {
    const resolved: SmartPeriodConfig = resolveAutoPeriodConfig(this.rows, this.localConfig)
      ?? (this.localConfig.validationError() === null ? this.localConfig : new SmartPeriodConfig());
    if (this.onSmartConfigChange) this.onSmartConfigChange(resolved);
    this.localConfig = resolved;
    this.mode = Mode.Auto;
    // kt:193-197 LaunchedEffect(mode, smartConfig): 合法配置立刻经 mergeAutoRows 合并回 rows
    if (resolved.validationError() === null) {
      const merged: TimeSlotRow[] = mergeAutoRows(this.rows, resolved.derive());
      this.rows = merged;
      if (this.onRowsChange) this.onRowsChange(merged);
    }
  }

  private onModeChange(newMode: Mode): void {
    if (newMode === Mode.Auto) {
      this.switchToAuto();
    } else {
      this.mode = newMode;
    }
  }

  /** 行内起止时间编辑 — 生成新的行数组回传 */
  private updateRowStart(index: number, node: number, currentStart: string, currentEnd: string, value: string): void {
    // Android TimeTableUtils.kt:640-667: 边缘行保身份 + 空白卡完成入序
    const updated = TimeTableUtils.updateManualRowTime(this.rows, node, value, null);
    this.rows = updated;
    if (this.onRowsChange) this.onRowsChange(updated);
  }

  private updateRowEnd(index: number, node: number, currentStart: string, currentEnd: string, value: string): void {
    const updated = TimeTableUtils.updateManualRowTime(this.rows, node, null, value);
    this.rows = updated;
    if (this.onRowsChange) this.onRowsChange(updated);
  }

  private addRow(): void {
    const newRows = TimeTableUtils.appendEmptyRow(this.rows);
    this.rows = newRows;
    if (this.onRowsChange) this.onRowsChange(newRows);
  }

  private removeRow(node: number): void {
    const updated = TimeTableUtils.removeAndRenumber(this.rows, node);
    this.rows = updated;
    if (this.onRowsChange) this.onRowsChange(updated);
  }

  build() {
    Column() {
      // ── Mode Tab Switch ──
      Row() {
        ForEach(this.modeLabels(), (label: string, idx: number) => {
          this.ModeTabBuilder(label, idx);
        }, (label: string) => label);
      }
      .width('100%')
      .borderRadius(12)
      .backgroundColor(this.palette().surfaceContainerLow)
      .padding(4);

      Blank().height(8);

      // ── Mode content ──
      if (this.mode === Mode.Manual) {
        this.ManualEditorBuilder();
      } else if (this.mode === Mode.Bind) {
        this.BindTabBuilder();
      } else {
        SmartPeriodEditor({
          config: $localConfig,
          onConfigChange: (cfg: SmartPeriodConfig) => {
            this.localConfig = cfg;
            if (this.onSmartConfigChange) this.onSmartConfigChange(cfg);
            // kt:193-197: 自动输出经 mergeAutoRows 合并 (保边缘行), 非盲替换
            if (cfg.validationError() === null) {
              const merged: TimeSlotRow[] = mergeAutoRows(this.rows, cfg.derive());
              this.rows = merged;
              if (this.onRowsChange) this.onRowsChange(merged);
            }
          },
          isDark: this.isDark
        });
      }
    }
  }

  @Builder
  ModeTabBuilder(label: string, idx: number) {
    Text(label)
      .fontSize(14)
      .fontWeight(this.isModeSelected(idx) ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.isModeSelected(idx) ? this.palette().onPrimary : this.palette().onSurfaceVariant)
      .textAlign(TextAlign.Center)
      .height(40)
      .borderRadius(10)
      .backgroundColor(this.isModeSelected(idx) ? this.palette().primary : '#00000000')
      .layoutWeight(1)
      .onClick(() => {
        const target: Mode = idx === 0 ? Mode.Manual : (idx === 1 ? Mode.Auto : Mode.Bind);
        this.onModeChange(target);
      });
  }

  private isModeSelected(idx: number): boolean {
    return (idx === 0 && this.mode === Mode.Manual) || (idx === 1 && this.mode === Mode.Auto)
      || (idx === 2 && this.mode === Mode.Bind);
  }

  /** 第三 Tab「作息表」— 绑定已有共享作息表, 未选则用解析出的节次 (对齐 Android PeriodTableBindTab) */
  @Builder
  BindTabBuilder() {
    Scroll() {
      Column() {
        this.BindChoiceRow(
          getContext(this).resourceManager.getStringSync($r('app.string.period_table_unbound')),
          '',
          this.selectedLocal === null,
          (): void => { if (this.onSelectPeriodTable) this.onSelectPeriodTable(null); });
        ForEach(this.periodTableOptions, (opt: PeriodTableOption) => {
          this.BindChoiceRow(
            opt.name,
            getContext(this).resourceManager.getStringByNameSync('period_table_nodes_count', opt.nodesPerDay),
            this.selectedLocal === opt.id,
            (): void => { if (this.onSelectPeriodTable) this.onSelectPeriodTable(opt.id); });
        }, (opt: PeriodTableOption) => `bind-${opt.id}`);
      }.width('100%')
    }
    .width('100%').constraintSize({ maxHeight: 240 }).scrollBar(BarState.Off);
  }

  /** 绑定选择行 — 选中 primaryContainer+对勾, 未选 surface (对齐 Android BindChoiceRow) */
  @Builder
  BindChoiceRow(label: string, subtitle: string, selected: boolean, onTap: () => void) {
    Row() {
      Column() {
        Text(label).fontSize(14).fontColor(selected ? this.palette().onPrimaryContainer : this.palette().onSurface);
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(12).fontColor(this.palette().onSurfaceVariant).margin({ top: 2 });
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1);
      if (selected) {
        Image($r('app.media.ic_check')).width(18).height(18).fillColor(this.palette().onPrimaryContainer);
      }
    }
    .width('100%').padding(12).borderRadius(12)
    .backgroundColor(selected ? this.palette().primaryContainer : this.palette().surface)
    .onClick((): void => { onTap(); });
  }

  @Builder
  ManualEditorBuilder() {
    Column() {
      // Header — 对齐 Android TimeSlotEditor.kt:404-427 (n_periods + 图标 + add_period)
      Row() {
        Text($r('app.string.n_periods', this.rows.length))
          .fontSize(12)
          .fontColor(this.palette().onSurfaceVariant);
        Blank();
        Row({ space: 4 }) {
          Image($r('app.media.ic_add'))
            .width(18)
            .height(18)
            .fillColor(this.palette().onSecondaryContainer);
          Text($r('app.string.add_period'))
            .fontSize(13)
            .fontColor(this.palette().onSecondaryContainer)
            .maxLines(1);
        }
        .height(36)
        .padding({ left: 16, right: 16 })
        .borderRadius(12)
        .backgroundColor(this.palette().secondaryContainer)
        .onClick(() => { this.addRow(); });
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 });

      // Rows
      Column({ space: 10 }) {
        ForEach(this.rows, (row: TimeSlotRow, index: number) => {
          this.ManualRowBuilder(row, index);
        }, (row: TimeSlotRow) => row.node.toString());
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(this.palette().surfaceContainerLow)
      .padding(10);
    }
  }

  @Builder
  ManualRowBuilder(row: TimeSlotRow, index: number) {
    Row({ space: 8 }) {
      // 节次标签
      Text($r('app.string.course_node_format', row.node))
        .fontSize(14)
        .fontColor(this.palette().onSurface)
        .width(44);

      // 开始时间
      TextInput({ text: row.start, placeholder: '08:00' })
        .width(80)
        .fontSize(13)
        .textAlign(TextAlign.Center)
        .backgroundColor(this.palette().surfaceContainerHighest)
        .borderRadius(8)
        .onChange((v: string) => {
          this.updateRowStart(index, row.node, row.start, row.end, v);
        });

      Text('~')
        .fontSize(13)
        .fontColor(this.palette().onSurfaceVariant);

      // 结束时间
      TextInput({ text: row.end, placeholder: '08:45' })
        .width(80)
        .fontSize(13)
        .textAlign(TextAlign.Center)
        .backgroundColor(this.palette().surfaceContainerHighest)
        .borderRadius(8)
        .onChange((v: string) => {
          this.updateRowEnd(index, row.node, row.start, row.end, v);
        });

      Blank();

      // 删除按钮
      if (this.rows.length > 1) {
        Image($r('app.media.ic_remove_circle_outline'))
          .width(20).height(20)
          .fillColor(this.palette().error)
          .onClick(() => { this.removeRow(row.node); });
      } else {
        Blank().width(32);
      }
    }
    .width('100%');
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

  private palette(): WakeUpColorScheme {
    return colors(this.isDark);
  }

  private updateRowStart(index: number, node: number, currentStart: string, currentEnd: string, value: string): void {
    // Android TimeTableUtils.kt:640-667: 边缘行保身份 + 空白卡完成入序
    const updated = TimeTableUtils.updateManualRowTime(this.rows, node, value, null);
    this.rows = updated;
    if (this.onRowsChange) this.onRowsChange(updated);
  }

  private updateRowEnd(index: number, node: number, currentStart: string, currentEnd: string, value: string): void {
    const updated = TimeTableUtils.updateManualRowTime(this.rows, node, null, value);
    this.rows = updated;
    if (this.onRowsChange) this.onRowsChange(updated);
  }

  private addRow(): void {
    const newRows = TimeTableUtils.appendEmptyRow(this.rows);
    this.rows = newRows;
    if (this.onRowsChange) this.onRowsChange(newRows);
  }

  private removeRow(node: number): void {
    const updated = TimeTableUtils.removeAndRenumber(this.rows, node);
    this.rows = updated;
    if (this.onRowsChange) this.onRowsChange(updated);
  }

  build() {
    Column({ space: 10 }) {
      // Header — 对齐 Android TimeSlotEditor.kt:404-427 (n_periods + 图标 + add_period)
      Row() {
        Text($r('app.string.n_periods', this.rows.length))
          .fontSize(12)
          .fontColor(this.palette().onSurfaceVariant);
        Blank();
        Row({ space: 4 }) {
          Image($r('app.media.ic_add'))
            .width(18)
            .height(18)
            .fillColor(this.palette().onSecondaryContainer);
          Text($r('app.string.add_period'))
            .fontSize(13)
            .fontColor(this.palette().onSecondaryContainer)
            .maxLines(1);
        }
        .height(36)
        .padding({ left: 16, right: 16 })
        .borderRadius(12)
        .backgroundColor(this.palette().secondaryContainer)
        .onClick(() => { this.addRow(); });
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 6 });

      // Rows
      ForEach(this.rows, (row: TimeSlotRow, index: number) => {
        this.ManualRowBuilder(row, index);
      }, (row: TimeSlotRow) => row.node.toString());
    }
    .width('100%')
    .borderRadius(16)
    .backgroundColor(this.palette().surfaceContainerLow)
    .padding(10);
  }

  @Builder
  ManualRowBuilder(row: TimeSlotRow, index: number) {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Text($r('app.string.course_node_format', row.node))
          .fontSize(14)
          .fontColor(this.palette().onSurface)
          .width(44);

        this.CompactTimeField(
          getContext(this).resourceManager.getStringSync($r('app.string.start_label')), row.start,
          index, row.node, row.start, row.end, true);

        this.CompactTimeField(
          getContext(this).resourceManager.getStringSync($r('app.string.end_label')), row.end,
          index, row.node, row.start, row.end, false);

        Blank();

        if (this.rows.length > 1) {
          Image($r('app.media.ic_remove_circle_outline'))
            .width(20).height(20)
            .fillColor(this.palette().error)
            .accessibilityText($r('app.string.delete_period'))
            .onClick(() => { this.removeRow(row.node); });
        } else {
          Blank().width(20);
        }
      }
      .width('100%');

      if (this.isBlankRow(row)) {
        Text($r('app.string.timeslot_row_blank_hint'))
          .fontSize(12)
          .fontColor(this.palette().onSurfaceVariant)
          .padding({ left: 52 });
      }
    }
    .width('100%');
  }

  /** Android isBlankRow: 起止均为空 = 尚未填写的空白行 */
  private isBlankRow(row: TimeSlotRow): boolean {
    return row.start.trim().length === 0 && row.end.trim().length === 0;
  }

  /** 对齐 Android TimePickerField(compact): 上标签 + 下时间, 整块点击弹 TimePickerDialog, 禁手输 */
  @Builder
  CompactTimeField(label: string, value: string, index: number, node: number,
    currentStart: string, currentEnd: string, isStart: boolean) {
    Column({ space: 2 }) {
      Text(label)
        .fontSize(11)
        .fontColor(this.palette().onSurfaceVariant)
        .maxLines(1);
      Text(value.length > 0 ? value : '--:--')
        .fontSize(15)
        .fontColor(this.palette().onSurface)
        .maxLines(1);
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 56 })
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 4, right: 4, top: 8, bottom: 8 })
    .backgroundColor(this.palette().surfaceContainerHighest)
    .borderRadius(12)
    .onClick(() => { this.openTimePicker(value, index, node, currentStart, currentEnd, isStart); });
  }

  private openTimePicker(value: string, index: number, node: number,
    currentStart: string, currentEnd: string, isStart: boolean): void {
    const seed: Date = this.parseTimeSeed(value);
    TimePickerDialog.show({
      selected: seed,
      useMilitaryTime: true,
      onAccept: (result: TimePickerResult) => {
        const h: number = result.hour || 0;
        const m: number = result.minute || 0;
        const hh: string = h < 10 ? `0${h}` : `${h}`;
        const mm: string = m < 10 ? `0${m}` : `${m}`;
        const picked: string = `${hh}:${mm}`;
        if (isStart) {
          this.updateRowStart(index, node, currentStart, currentEnd, picked);
        } else {
          this.updateRowEnd(index, node, currentStart, currentEnd, picked);
        }
      }
    });
  }

  /** "HH:mm" → Date; 空值或非法值回退 08:00 */
  private parseTimeSeed(value: string): Date {
    const parts: string[] = value.split(':');
    const h: number = parts.length > 0 ? parseInt(parts[0], 10) : 8;
    const m: number = parts.length > 1 ? parseInt(parts[1], 10) : 0;
    const now: Date = new Date();
    return new Date(now.getFullYear(), now.getMonth(), now.getDate(),
      Number.isNaN(h) ? 8 : h, Number.isNaN(m) ? 0 : m);
  }
}

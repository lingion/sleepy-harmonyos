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

import { TimeTableUtils, findConflictForSlot, PeriodValidationResult } from '../utils/TimeTableUtils';
import { TimeSlotRow, SmartPeriodConfig } from '../model/ScheduleData';
import { SmartPeriodEditor } from './SmartPeriodEditor';
import { SegmentedSwitcher } from './SegmentedSwitcher';
import { TimePickerField } from './DateTimePickers';
import { withAlpha } from '../utils/HolidayGrey';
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
  @Prop @Watch('syncConfig') smartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  @Prop isDark: boolean = false;
  onRowsChange?: (rows: TimeSlotRow[]) => void;
  onSmartConfigChange?: (config: SmartPeriodConfig) => void;
  @State private mode: Mode = Mode.Manual;
  /** Local mutable copy of smartConfig — kept in sync for Auto mode persistence */
  @State private localConfig: SmartPeriodConfig = new SmartPeriodConfig();
  /** 绑定选择 — 对齐 Android TimeSlotEditor 第三 Tab「作息表」(可选, 缺省不渲染) */
  @Prop periodTableOptions: PeriodTableOption[] = [];
  @Prop @Watch('syncSelected') selectedPeriodTableId: number | null = null;
  onSelectPeriodTable?: (id: number | null) => void;
  /** Android excludePeriodTableId — 作息表编辑页排除自己(禁自引用) */
  excludePeriodTableId: number | null = null;
  /** 选中态本地镜像 — 点选后先本地更新再回调父层; 父层改值时由 syncSelected 同步回来 */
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

  /** 父层异步载入或切换作息表后同步自动模式配置 */
  private syncConfig(): void {
    this.localConfig = this.smartConfig;
  }

  /** 父层改变绑定目标 (异步载入、取消换绑) 后同步选中态 */
  private syncSelected(): void {
    this.selectedLocal = this.selectedPeriodTableId;
  }

  /** 按节次号取最新行: 列表键只有节次号, 直接用闭包里的旧行会停在改动前的时间 */
  private rowOf(node: number): TimeSlotRow {
    for (const row of this.rows) {
      if (row.node === node) {
        return row;
      }
    }
    return new TimeSlotRow(node, '', '');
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
  private updateRowStart(node: number, value: string): void {
    // Android TimeTableUtils.kt:640-667: 边缘行保身份 + 空白卡完成入序
    const updated = TimeTableUtils.updateManualRowTime(this.rows, node, value, null);
    this.rows = updated;
    if (this.onRowsChange) this.onRowsChange(updated);
  }

  private updateRowEnd(node: number, value: string): void {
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
      // ── Mode Tab Switch — Android ModeTabSwitch = SegmentedSwitcher(同款分段选择器) ──
      SegmentedSwitcher({
        labels: this.modeLabels(),
        selectedIndex: this.modeIndex(),
        isDark: this.isDark,
        onSelect: (idx: number) => {
          const target: Mode = idx === 0 ? Mode.Manual : (idx === 1 ? Mode.Auto : Mode.Bind);
          this.onModeChange(target);
        }
      })
        .margin({ bottom: 8 });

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

  private modeIndex(): number {
    return this.mode === Mode.Manual ? 0 : (this.mode === Mode.Auto ? 1 : 2);
  }

  /** 第三 Tab「作息表」— 绑定已有共享作息表, 未选则用解析出的节次 (对齐 Android PeriodTableBindTab) */
  /** Android PeriodTableBindTab: options.filterNot { it.id == excludePeriodTableId } */
  private bindOptions(): PeriodTableOption[] {
    if (this.excludePeriodTableId === null) {
      return this.periodTableOptions;
    }
    return this.periodTableOptions.filter(
      (o: PeriodTableOption): boolean => o.id !== this.excludePeriodTableId);
  }

  private selectBind(id: number | null): void {
    this.selectedLocal = id;
    if (this.onSelectPeriodTable) this.onSelectPeriodTable(id);
  }

  @Builder
  BindTabBuilder() {
    Scroll() {
      Column({ space: 6 }) {
        this.BindChoiceRow(null,
          getContext(this).resourceManager.getStringSync($r('app.string.period_table_unbound')), '');
        ForEach(this.bindOptions(), (opt: PeriodTableOption) => {
          this.BindChoiceRow(opt.id, opt.name,
            getContext(this).resourceManager.getStringByNameSync('period_table_nodes_count', opt.nodesPerDay));
        }, (opt: PeriodTableOption) => `bind-${opt.id}-${opt.name}-${opt.nodesPerDay}`);
      }.width('100%')
    }
    .align(Alignment.TopStart)
    .width('100%').constraintSize({ maxHeight: 240 }).scrollBar(BarState.Off);
  }

  /** 绑定选择行 — 选中 primaryContainer+对勾, 未选 surface (对齐 Android BindChoiceRow)。
   *  选中态在内部读取状态: 按值传进来的布尔只在首次渲染时求值, 点选后不会刷新。 */
  @Builder
  BindChoiceRow(id: number | null, label: string, subtitle: string) {
    Row() {
      Column() {
        Text(label).fontSize(14).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.selectedLocal === id ? this.palette().onPrimaryContainer : this.palette().onSurface);
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(12).fontColor(this.palette().onSurfaceVariant);
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1);
      if (this.selectedLocal === id) {
        Image($r('app.media.ic_check')).width(18).height(18).fillColor(this.palette().onPrimaryContainer)
          .margin({ left: 8 });
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(12)
    .backgroundColor(this.selectedLocal === id ? this.palette().primaryContainer : this.palette().surface)
    .alignItems(VerticalAlign.Center)
    .onClick((): void => { this.selectBind(id); });
  }

  @Builder
  ManualEditorBuilder() {
    Column() {
      // Header — 对齐 Android TimeSlotEditor.kt:404-427 (n_periods + 图标 + add_period)
      Row() {
        Text(getContext(this).resourceManager.getStringSync($r('app.string.n_periods').id, this.rows.length))
          .fontSize(12)
          .fontColor(this.palette().onSurfaceVariant);
        Blank();
        Row({ space: 4 }) {
          Image($r('app.media.ic_add'))
            .width(18)
            .height(18)
            .fillColor(this.palette().onSecondaryContainer);
          Text($r('app.string.add_period'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().onSecondaryContainer)
            .maxLines(1);
        }
        .constraintSize({ minHeight: 40 })
        .padding({ left: 24, right: 24, top: 8, bottom: 8 })
        .borderRadius(12)
        .backgroundColor(this.palette().secondaryContainer)
        .onClick(() => { this.addRow(); });
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, bottom: 6 });

      // Rows
      Column({ space: 10 }) {
        ForEach(this.rows, (row: TimeSlotRow) => {
          this.ManualRowBuilder(row.node);
        }, (row: TimeSlotRow) => row.node.toString());
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(this.palette().surfaceContainerLow)
      .padding(10);
    }
  }

  /** Android TimeSlotRowItem: 行容器 clip(medium12)+bg(空白 secondaryContainer/冲突 errorContainer@0.4/正常 surface)
   *  +padding(h10,v8)+spacedBy8; 节次标签 width44 bodyMedium; TimePickerField compact weight1;
   *  删除 IconButton size48 内 icon20(不可删 Spacer width48); 空白注脚/冲突文案 padding(start12,end12,bottom4) bodySmall */
  @Builder
  ManualRowBuilder(node: number) {
    Column() {
      Row({ space: 8 }) {
        // 节次标签 — bodyMedium, width44
        Text(getContext(this).resourceManager.getStringSync($r('app.string.course_node_format').id, String(node)))
          .fontSize(14)
          .fontColor(this.palette().onSurface)
          .width(44);

        // 开始时间 — TimePickerField(compact) weight1, 禁手输
        Column() {
          TimePickerField({
            value: this.rowOf(node).start,
            label: getContext(this).resourceManager.getStringSync($r('app.string.start_label')),
            isDark: this.isDark,
            compact: true,
            onValueChange: (v: string) => {
              this.updateRowStart(node, v);
            }
          });
        }.layoutWeight(1);

        // 结束时间
        Column() {
          TimePickerField({
            value: this.rowOf(node).end,
            label: getContext(this).resourceManager.getStringSync($r('app.string.end_label')),
            isDark: this.isDark,
            compact: true,
            onValueChange: (v: string) => {
              this.updateRowEnd(node, v);
            }
          });
        }.layoutWeight(1);

        // 删除 — 48 触控盒内 20 图标; 不可删时同宽占位
        if (this.rows.length > 1) {
          Row() {
            Image($r('app.media.ic_remove_circle_outline'))
              .width(20).height(20)
              .fillColor(this.palette().error)
              .accessibilityText($r('app.string.delete_period'));
          }
          .width(48).height(48)
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.removeRow(node); });
        } else {
          Row().width(48);
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(12)
      .backgroundColor(this.rowContainerColor(this.rowOf(node)));

      // 空白行注脚 — padding(start12,end12,bottom4) bodySmall onSurfaceVariant
      if (this.isBlankRow(this.rowOf(node))) {
        Text($r('app.string.timeslot_row_blank_hint'))
          .fontSize(12)
          .fontColor(this.palette().onSurfaceVariant)
          .width('100%')
          .padding({ left: 12, right: 12, bottom: 4 });
      }
      // 冲突文案 — bodySmall error, 同注脚几何
      if (this.rowConflictMessage(this.rowOf(node)).length > 0) {
        Text(this.rowConflictMessage(this.rowOf(node)))
          .fontSize(12)
          .fontColor(this.palette().error)
          .width('100%')
          .padding({ left: 12, right: 12, bottom: 4 });
      }
    }
    .width('100%');
  }

  /** Android isBlankRow: 起止均为空 = 尚未填写的空白行 */
  private isBlankRow(row: TimeSlotRow): boolean {
    return row.start.trim().length === 0 && row.end.trim().length === 0;
  }

  /** 行容器色 — 冲突 errorContainer@0.4 / 空白 secondaryContainer / 正常 surface */
  private rowContainerColor(row: TimeSlotRow): string {
    if (this.rowConflict(row) !== null) {
      return withAlpha(this.palette().errorContainer, 0.4);
    }
    if (this.isBlankRow(row)) {
      return this.palette().secondaryContainer;
    }
    return this.palette().surface;
  }

  private rowConflict(row: TimeSlotRow): PeriodValidationResult | null {
    return findConflictForSlot(this.rows, row.node);
  }

  private rowConflictMessage(row: TimeSlotRow): string {
    const c = this.rowConflict(row);
    return c === null ? '' : c.errorMessage(getContext(this));
  }
}

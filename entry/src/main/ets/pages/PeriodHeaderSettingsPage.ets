/**
 * PeriodHeaderSettingsPage — 节次表头设置
 *
 * 对齐 Android PeriodHeaderSettingsScreen.kt 的六项能力:
 *   表头样式 (arabic/chinese/financial/circled/roman, AppPrefs KEY_PERIOD_HEADER_STYLE)
 *   表头布局 (legacy / three_line, KEY_PERIOD_HEADER_LAYOUT)
 *   显示 "X" (KEY_PERIOD_HEADER_SHOW_X)
 *   隐藏时间行 (KEY_PERIOD_HEADER_HIDE_TIME, 仅 legacy)
 *   悬挂偏移 hanging (-1..1, KEY_PERIOD_HEADER_HANGING, 仅 three_line)
 *   时间对齐 (dash / center, KEY_PERIOD_HEADER_TIME_ALIGNMENT, legacy 且未隐藏时间)
 *
 * 持久层: utils/PeriodHeaderFormatter.ets 后半部的 period_header_* 读写层
 * (AppPrefs.ets 只导出键常量无读写函数且一行不许改; 键名/默认值与 Android AppPrefs.kt:838-893 对齐)。
 * 本页预览与「当前表头」实时消费 utils/PeriodHeaderFormatter.ets 的纯格式化函数
 * (真源 = Android PeriodHeaderFormatter.kt), 样式/显示 X 改动即刻反映到预览。
 *
 * 边界说明 (与旧注释的差异): 旧注释称六键"没有渲染层消费方, 做成开关看不出变化" —
 * 现在偏好层 + 预览消费已就位, 网格渲染层 (components/CourseTableView.ets) 已接线消费
 * 表头样式 (PeriodHeaderFormatter.range), 本页原编译可达闸方法 compileGateSmoke 与
 * 三个 util import 已随之删除 (编译可达性改由 CourseTableView 这一真实消费方保证)。
 */
import { router, promptAction } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { TimeSlotEditorManualOnly } from '../components/TimeSlotEditor';
import { WidgetUpdater } from '../widgets/WidgetUpdater';
import {
  PeriodHeaderFormatter, getPeriodHeaderStyle, setPeriodHeaderStyle,
  getPeriodHeaderLayout, setPeriodHeaderLayout,
  getPeriodHeaderHanging, setPeriodHeaderHanging,
  isPeriodHeaderShowX, setPeriodHeaderShowX,
  isPeriodHeaderHideTime, setPeriodHeaderHideTime,
  getPeriodHeaderTimeAlignment, setPeriodHeaderTimeAlignment
} from '../utils/PeriodHeaderFormatter';

// 表头样式档位 — 与 Android HeaderStylePreviews (PeriodHeaderSettingsScreen.kt:194-200) 同序
const STYLE_KEYS: string[] = ['arabic', 'chinese', 'financial', 'circled', 'roman'];
const STYLE_CAPTIONS: string[] = ['1 2 3', '一 二 三', '壹 贰 叁', '① ② ③', 'Ⅰ Ⅱ Ⅲ'];
// 布局/对齐档位 — 文案对齐 Android strings.xml:1025/1028/1035-1036
// 标签改由资源键直取: appearance_layout_legacy / appearance_layout_three_line /
// appearance_header_alignment_dash / appearance_header_alignment_center
const LAYOUT_KEYS: string[] = ['legacy', 'three_line'];
const ALIGN_KEYS: string[] = ['dash', 'center'];

@Entry
@Component
struct PeriodHeaderSettingsPage {
  @State tables: TimeTableEntity[] = [];
  @State selectedTableId: number = 0;
  @State slotRows: TimeSlotRow[] = [];
  @State loaded: boolean = false;
  @State errorMessage: string = '';
  // ── 表头偏好 (六键, 对齐 Android PeriodHeaderSettingsScreen 的六项能力) ──
  @State headerStyle: string = 'arabic';
  @State headerLayout: string = 'legacy';
  @State hangingUnits: number = 0;
  @State showX: boolean = false;
  @State hideTime: boolean = false;
  @State timeAlignment: string = 'dash';
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      // 表头六键初值 — 经 utils/PeriodHeaderFormatter.ets 读写层 (AppPrefs.ets 未动)
      const ctx: Context = getContext(this);
      this.headerStyle = getPeriodHeaderStyle(ctx);
      this.headerLayout = getPeriodHeaderLayout(ctx);
      this.hangingUnits = getPeriodHeaderHanging(ctx);
      this.showX = isPeriodHeaderShowX(ctx);
      this.hideTime = isPeriodHeaderHideTime(ctx);
      this.timeAlignment = getPeriodHeaderTimeAlignment(ctx);
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      this.tables = await this.repo.getAllTables();
      const def: TimeTableEntity | undefined = this.tables.find((t: TimeTableEntity) => t.isDefault);
      const first: TimeTableEntity | undefined = def ?? this.tables[0];
      if (first !== undefined) {
        this.selectedTableId = first.id;
        this.slotRows = TimeTableUtils.parseTimeSlotRows(first.timeJson);
      }
      this.loaded = true;
    } catch (e) {
      console.error('PeriodHeaderSettingsPage: load failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  private selectTable(id: number): void {
    this.selectedTableId = id;
    const hit: TimeTableEntity | undefined = this.tables.find((t: TimeTableEntity) => t.id === id);
    this.slotRows = hit === undefined ? [] : TimeTableUtils.parseTimeSlotRows(hit.timeJson);
  }

  private currentTable(): TimeTableEntity | null {
    const hit: TimeTableEntity | undefined =
      this.tables.find((t: TimeTableEntity) => t.id === this.selectedTableId);
    return hit ?? null;
  }

  /** 编辑器改动 → 立即写回课表 */
  private async onRowsChange(rows: TimeSlotRow[]): Promise<void> {
    const table: TimeTableEntity | null = this.currentTable();
    if (table === null || !this.repo) return;
    const next: TimeTableEntity = new TimeTableEntity({
      id: table.id,
      name: table.name,
      startDate: table.startDate,
      maxWeek: table.maxWeek,
      nodesPerDay: rows.length,
      timeJson: TimeTableUtils.buildTimeJsonFromRows(rows),
      color: table.color,
      isDefault: table.isDefault,
      smartConfigJson: table.smartConfigJson,
      createdAt: table.createdAt,
      periodTableId: table.periodTableId,
      preBindSnapshotJson: table.preBindSnapshotJson,
      reminderEnabled: table.reminderEnabled,
      reminderOverride: table.reminderOverride,
      importSourceJson: table.importSourceJson,
      jwSchoolSourceJson: table.jwSchoolSourceJson,
      jwSchoolSourceVerified: table.jwSchoolSourceVerified
    });
    try {
      await this.repo.updateTable(next);
      this.tables = await this.repo.getAllTables();
      WidgetUpdater.refreshAll().catch((e: Error): void => {
        console.error('PeriodHeaderSettingsPage: refreshWidgets failed', e.message);
      });
    } catch (e) {
      console.error('PeriodHeaderSettingsPage: updateTable failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_save_failed')) });
    }
  }

  // ─── 表头偏好处理器 — 写 utils/PeriodHeaderFormatter.ets 读写层, @State 驱动预览 ──

  private selectStyle(styleKey: string): void {
    this.headerStyle = styleKey;
    setPeriodHeaderStyle(getContext(this), styleKey);
  }

  private selectLayout(layoutKey: string): void {
    this.headerLayout = layoutKey;
    setPeriodHeaderLayout(getContext(this), layoutKey);
  }

  private toggleShowX(v: boolean): void {
    this.showX = v;
    setPeriodHeaderShowX(getContext(this), v);
  }

  private toggleHideTime(v: boolean): void {
    this.hideTime = v;
    setPeriodHeaderHideTime(getContext(this), v);
  }

  private selectTimeAlignment(v: string): void {
    this.timeAlignment = v;
    setPeriodHeaderTimeAlignment(getContext(this), v);
  }

  /** 悬挂偏移 — Android GlassSlider steps=19 (0.1 步进); 拖动改状态, 松手落库 (SliderChangeMode.End) */
  private onHangingChange(value: number, mode: SliderChangeMode): void {
    const rounded: number = Math.round(value * 10) / 10;
    this.hangingUnits = rounded;
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      setPeriodHeaderHanging(getContext(this), rounded);
    }
  }

  /** 预览标签 — 与 Android HeaderStylePreviews 同口径: 预览槽 = 单节 (node 12); showX 开 → fullLabel, 关 → range(12,12)=label */
  private previewLabelFor(styleKey: string): string {
    if (this.showX) {
      return PeriodHeaderFormatter.fullLabel(12, styleKey);
    }
    return PeriodHeaderFormatter.range(12, 12, styleKey);
  }

  /** 「当前表头」行标签 — 渲染真源 PeriodHeaderFormatter; showX 开 → 第X节 */
  private currentRowLabel(slot: TimeSlotRow): string {
    if (this.showX) {
      return PeriodHeaderFormatter.fullLabel(slot.node, this.headerStyle);
    }
    return PeriodHeaderFormatter.range(slot.node, slot.node, this.headerStyle);
  }

  build() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.pg_period_header_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      if (!this.loaded) {
        Column() {
          Text($r('app.string.pg_loading')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else if (this.tables.length === 0) {
        Column() {
          Text($r('app.string.schedule_empty')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else {
        Scroll() {
          Column({ space: 12 }) {
            if (this.errorMessage.length > 0) {
              Text(this.errorMessage).fontSize(13)
                .fontColor(colors(this.isDark).onErrorContainer).padding(12).width('100%')
                .borderRadius(16).backgroundColor(colors(this.isDark).errorContainer);
            }

            this.SectionHeader($r('app.string.pg_pick_table'), $r('app.string.pg_header_pick_sub'));

            Column() {
              ForEach(this.tables, (table: TimeTableEntity) => {
                Row() {
                  Column() {
                    Text(table.name).fontSize(15)
                      .fontColor(this.selectedTableId === table.id
                        ? colors(this.isDark).primary : colors(this.isDark).onSurface);
                    Text($r('app.string.period_table_nodes_count', table.nodesPerDay))
                      .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                  if (this.selectedTableId === table.id) {
                    Text('✓').fontSize(16).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
                  }
                }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 })
                 .onClick(() => { this.selectTable(table.id); });
              }, (table: TimeTableEntity) => `table-${table.id}`);
            }.width('100%').padding(16).borderRadius(20)
             .backgroundColor(colors(this.isDark).surfaceContainer);

            this.SectionHeader($r('app.string.pg_period_time_section'), $r('app.string.pg_period_time_section_sub'));

            Column() {
              TimeSlotEditorManualOnly({
                rows: $slotRows,
                isDark: this.isDark,
                onRowsChange: (rows: TimeSlotRow[]) => { this.onRowsChange(rows); }
              });
            }.width('100%').padding(16).borderRadius(20)
             .backgroundColor(colors(this.isDark).surfaceContainer);

            this.SectionHeader($r('app.string.appearance_header_style'), $r('app.string.pg_header_style_sub'));

            Row({ space: 8 }) {
              ForEach(STYLE_KEYS, (key: string, idx: number) => {
                Column() {
                  Text(this.previewLabelFor(key))
                    .fontSize(16).fontWeight(FontWeight.Bold).maxLines(1)
                    .fontColor(this.headerStyle === key
                      ? colors(this.isDark).onPrimaryContainer
                      : colors(this.isDark).onSurface);
                  Text(STYLE_CAPTIONS[idx]).fontSize(11).margin({ top: 4 })
                    .fontColor(this.headerStyle === key
                      ? colors(this.isDark).onPrimaryContainer
                      : colors(this.isDark).onSurfaceVariant);
                }
                .layoutWeight(1)
                .padding({ top: 12, bottom: 12 })
                .borderRadius(14)
                .backgroundColor(this.headerStyle === key
                  ? colors(this.isDark).primaryContainer
                  : colors(this.isDark).surfaceContainerHigh)
                .onClick(() => { this.selectStyle(key); });
              }, (key: string) => `style-${key}`);
            }.width('100%');

            this.SectionHeader($r('app.string.appearance_header_layout'), $r('app.string.pg_header_layout_sub'));

            Row({ space: 8 }) {
              ForEach(LAYOUT_KEYS, (key: string, idx: number) => {
                Text(key === 'legacy'
                  ? $r('app.string.appearance_layout_legacy')
                  : $r('app.string.appearance_layout_three_line'))
                  .fontSize(14)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 10, bottom: 10 })
                  .borderRadius(12)
                  .fontColor(this.headerLayout === key
                    ? colors(this.isDark).onPrimaryContainer
                    : colors(this.isDark).onSurface)
                  .backgroundColor(this.headerLayout === key
                    ? colors(this.isDark).primaryContainer
                    : colors(this.isDark).surfaceContainerHigh)
                  .onClick(() => { this.selectLayout(key); });
              }, (key: string) => `layout-${key}`);
            }.width('100%');

            this.SectionHeader($r('app.string.pg_display_options_section'), $r('app.string.pg_header_display_sub'));

            Column() {
              Row() {
                Text($r('app.string.pg_header_show_x')).fontSize(14).layoutWeight(1)
                  .fontColor(colors(this.isDark).onSurface);
                Toggle({ type: ToggleType.Switch, isOn: this.showX })
                  .onChange((v: boolean) => { this.toggleShowX(v); });
              }.width('100%').padding({ top: 6, bottom: 6 });

              if (this.headerLayout === 'legacy') {
                Row() {
                  Column() {
                    Text($r('app.string.appearance_header_hide_time')).fontSize(14).fontColor(colors(this.isDark).onSurface);
                    Text($r('app.string.pg_header_hide_time_sub'))
                      .fontSize(11).margin({ top: 2 })
                      .fontColor(colors(this.isDark).onSurfaceVariant);
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start);
                  Toggle({ type: ToggleType.Switch, isOn: this.hideTime })
                    .onChange((v: boolean) => { this.toggleHideTime(v); });
                }.width('100%').padding({ top: 6, bottom: 6 });
              }

              if (this.headerLayout === 'three_line') {
                Text($r('app.string.appearance_header_hanging', this.hangingUnits.toFixed(1)))
                  .fontSize(12).margin({ top: 6 })
                  .fontColor(colors(this.isDark).onSurfaceVariant);
                Slider({ value: this.hangingUnits, min: -1, max: 1, step: 0.1 })
                  .width('100%').margin({ top: 4 })
                  .onChange((value: number, mode: SliderChangeMode) => { this.onHangingChange(value, mode); });
              }
            }.width('100%').padding(16).borderRadius(20)
             .backgroundColor(colors(this.isDark).surfaceContainer);

            if (this.headerLayout === 'legacy' && !this.hideTime) {
              this.SectionHeader($r('app.string.appearance_header_time_alignment'), $r('app.string.pg_time_align_sub'));
              Row({ space: 8 }) {
                ForEach(ALIGN_KEYS, (key: string, idx: number) => {
                  Text(key === 'dash'
                    ? $r('app.string.appearance_header_alignment_dash')
                    : $r('app.string.appearance_header_alignment_center'))
                    .fontSize(14)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .padding({ top: 10, bottom: 10 })
                    .borderRadius(12)
                    .fontColor(this.timeAlignment === key
                      ? colors(this.isDark).onPrimaryContainer
                      : colors(this.isDark).onSurface)
                    .backgroundColor(this.timeAlignment === key
                      ? colors(this.isDark).primaryContainer
                      : colors(this.isDark).surfaceContainerHigh)
                    .onClick(() => { this.selectTimeAlignment(key); });
                }, (key: string) => `align-${key}`);
              }.width('100%');
            }

            this.SectionHeader($r('app.string.pg_header_current'), $r('app.string.pg_header_current_sub'));

            Column() {
              ForEach(this.slotRows, (slot: TimeSlotRow) => {
                Row() {
                  Text(this.currentRowLabel(slot)).fontSize(14)
                    .fontColor(colors(this.isDark).onSurface).width(64);
                  Text(`${slot.start}-${slot.end}`).fontSize(13)
                    .fontColor(colors(this.isDark).onSurfaceVariant);
                }.width('100%').padding({ top: 6, bottom: 6 });
              }, (slot: TimeSlotRow) => `slot-${slot.node}`);
            }.width('100%').padding(16).borderRadius(20)
             .backgroundColor(colors(this.isDark).surfaceContainer);

            Text($r('app.string.pg_header_note'))
              .fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 4, top: 4 });
          }
          .width('100%').padding({ left: 16, right: 16, bottom: 32 });
        }
        .layoutWeight(1).width('100%').scrollBar(BarState.Off);
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder SectionHeader(title: ResourceStr, subtitle: ResourceStr) {
    Column() {
      Text(title).fontSize(15).fontWeight(FontWeight.Bold).fontColor(colors(this.isDark).onBackground);
      Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
    }.width('100%').padding({ top: 8, left: 4 }).alignItems(HorizontalAlign.Start);
  }
}

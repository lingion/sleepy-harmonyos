/**
 * ImportSheet — 导入课表弹窗 (对齐 Android ImportSheet.kt 911L)
 * 功能：教务直连 / 文本导入 / 文件导入 / 预览(含冲突检测) / 三模式导入确认 / 节次时间编辑
 */
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from '../utils/DateUtils';
import { TimeTableUtils, parseTimeSlotRows } from '../utils/TimeTableUtils';
import { WakeUpColorScheme, SleepyThemeContext, colors } from '../theme/Theme';
import { parseSchedule } from '../parser/ScheduleParser';
import { picker, fileIo } from '@kit.CoreFileKit';

/** 导入模式 — 对齐 Android ImportApplyMode */
enum ImportApplyMode { NEW_TABLE, REPLACE_CURRENT, APPEND_NON_CONFLICT }

/** 课程冲突 */
interface CourseConflict { incoming: CourseEntity; existing: CourseEntity; }

interface ImportPreview {
  courses: CourseEntity[];
  sourceName: string;
  timeJson: string;
  startDate: string;
  /** 目标课表 id；0 = 无课表(仅允许新建) */
  targetTableId: number;
  targetTableName: string;
  conflicts: CourseConflict[];
}

/** 两课是否冲突 — 对齐 Android coursesConflict(a, b) */
function coursesConflict(a: CourseEntity, b: CourseEntity): boolean {
  if (a.day !== b.day) return false;
  if (a.endWeek < b.startWeek || b.endWeek < a.startWeek) return false;
  const aStart: number = a.startNode;
  const aEnd: number = a.startNode + a.step - 1;
  const bStart: number = b.startNode;
  const bEnd: number = b.startNode + b.step - 1;
  return aStart <= bEnd && bStart <= aEnd;
}

@Component
export struct ImportSheet {
  @Prop visible: boolean = false;
  @State textExpanded: boolean = false;
  @State inputText: string = '';
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State preview: ImportPreview | null = null;
  /** 二次确认对话框(选完模式后弹出,可编辑表名/日期/节次) */
  @State pendingMode: ImportApplyMode = ImportApplyMode.NEW_TABLE;
  @State showConfirm: boolean = false;
  @State confirmedStartDate: string = '';
  @State confirmedTableName: string = '';
  @State confirmedTimeRows: TimeSlotRow[] = [];
  @State confirmError: string = '';
  @Prop isDark: boolean = false;
  onImported?: () => void;
  onJwImport?: () => void;
  onDismiss?: () => void;

  private resetState(): void {
    this.inputText = '';
    this.errorMsg = '';
    this.preview = null;
    this.confirmedStartDate = '';
    this.confirmedTableName = '';
    this.confirmedTimeRows = [];
    this.confirmError = '';
    this.textExpanded = false;
    this.loading = false;
    this.showConfirm = false;
  }

  aboutToAppear(): void {
    try { this.resetState(); } catch (e) { console.error(`[ImportSheet] aboutToAppear failed: ${e}`); }
  }

  /** 构建预览(含冲突检测) — 对齐 buildImportPreview */
  async buildPreview(text: string): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      if (!text.trim()) { this.errorMsg = '内容为空'; return; }
      const result = parseSchedule(text, 0, '#FF6750A4');
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));

      const def = await repo.getDefaultTable();
      const targetTableId: number = def?.id ?? 0;
      const targetTableName: string = def?.name ?? '当前课表';

      // 冲突检测(仅当有目标课表时)
      let conflicts: CourseConflict[] = [];
      if (targetTableId > 0) {
        const existing: CourseEntity[] = await repo.getCourses(targetTableId);
        conflicts = result.courses.map((incoming: CourseEntity): CourseConflict | null => {
          for (const ex of existing) {
            if (coursesConflict(incoming, ex)) return { incoming, existing: ex };
          }
          return null;
        }).filter((c: CourseConflict | null): boolean => c !== null) as CourseConflict[];
      }

      // Android: startDate.ifBlank { existingTable?.startDate ?: LocalDate.now() }
      const importedDate: string = result.startDate
        || (def && def.startDate ? def.startDate : DateUtils.fullDate(new Date()));
      this.preview = {
        courses: result.courses,
        sourceName: result.tableName || '导入',
        timeJson: def?.timeJson || TimeTableUtils.DEFAULT_TIME_JSON,
        startDate: importedDate,
        targetTableId,
        targetTableName,
        conflicts
      };
      this.confirmedStartDate = importedDate;
      // Android: tableName.ifBlank { existingTable?.name ?: 默认 }
      this.confirmedTableName = result.tableName || (def?.name ?? '默认');
      this.confirmedTimeRows = parseTimeSlotRows(this.preview.timeJson);
    } catch (e) {
      console.error('ImportSheet: buildPreview failed', e);
      this.errorMsg = `导入失败：${e instanceof Error ? e.message : String(e)}`;
      this.preview = null;
    } finally { this.loading = false; }
  }

  async importFile(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      const options = new picker.DocumentSelectOptions();
      options.fileSuffixFilters = ['.json', '.ics', '.csv', '.txt'];
      options.maxSelectNumber = 1;
      const uris: string[] = await new picker.DocumentViewPicker(getContext(this)).select(options);
      if (uris.length === 0) return;
      const text: string = fileIo.readTextSync(uris[0]);
      this.inputText = text;
      this.textExpanded = true;
      await this.buildPreview(text);
    } catch (e) {
      console.error('ImportSheet: importFile failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
    } finally { this.loading = false; }
  }

  /** 用户在预览框选了模式 → 弹二次确认 */
  private chooseMode(mode: ImportApplyMode): void {
    this.pendingMode = mode;
    this.showConfirm = true;
  }

  /** 确认对话框校验 + 执行导入 — 对齐 ImportConfirmDialog.onConfirm + applyImportPreview */
  async applyImport(): Promise<void> {
    // 校验 — 文案对齐 strings.xml
    if (!this.confirmedStartDate.trim()) { this.confirmError = '请填写学期开始日期'; return; }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(this.confirmedStartDate)) { this.confirmError = '日期格式应为YYYY-MM-DD'; return; }
    const emptyRow: TimeSlotRow | undefined = this.confirmedTimeRows.find(
      (r: TimeSlotRow): boolean => r.start.trim() === '' || r.end.trim() === '');
    if (emptyRow) { this.confirmError = `第 ${emptyRow.node} 节时间不能为空`; return; }
    const invalidRow: TimeSlotRow | undefined = this.confirmedTimeRows.find(
      (r: TimeSlotRow): boolean => !/^\d{2}:\d{2}$/.test(r.start) || !/^\d{2}:\d{2}$/.test(r.end) || r.start >= r.end);
    if (invalidRow) { this.confirmError = `第 ${invalidRow.node} 节时间无效（开始须早于结束）`; return; }
    this.confirmError = '';

    if (!this.preview) return;
    this.loading = true;
    try {
      const repo = new ScheduleRepository(await SleepyDatabase.init(getContext(this)));
      const timeJson: string = TimeTableUtils.buildTimeJsonFromRows(this.confirmedTimeRows);
      const p = this.preview;

      if (this.pendingMode === ImportApplyMode.REPLACE_CURRENT) {
        // Android ReplaceCurrent: name = confirmedTableName.ifBlank { parseResult.tableName }
        const existing = await repo.getTable(p.targetTableId);
        if (existing) {
          existing.name = this.confirmedTableName.trim() || p.sourceName;
          existing.startDate = this.confirmedStartDate;
          existing.timeJson = timeJson;
          await repo.updateTable(existing);
        }
        const tagged = p.courses.map((c: CourseEntity): CourseEntity => { c.tableId = p.targetTableId; return c; });
        await repo.replaceCourses(p.targetTableId, tagged);
      } else if (this.pendingMode === ImportApplyMode.NEW_TABLE) {
        // Android ImportAsNew: maxWeek/nodesPerDay/color 继承 base(目标表),缺省 20/12/#FF6750A4
        const base = await repo.getTable(p.targetTableId);
        const tables = await repo.getAllTables();
        const t = new TimeTableEntity({
          name: this.uniqueName(
            this.confirmedTableName.trim() || p.sourceName,
            tables.map((x: TimeTableEntity): string => x.name)),
          startDate: this.confirmedStartDate,
          maxWeek: base ? base.maxWeek : 20,
          nodesPerDay: base ? base.nodesPerDay : 12,
          timeJson,
          color: base ? base.color : '#FF6750A4',
          isDefault: false
        });
        const newId = await repo.insertTable(t);
        const tagged = p.courses.map((c: CourseEntity): CourseEntity => { c.tableId = newId; return c; });
        await repo.insertCourses(tagged);
        await repo.setDefault(newId);
      } else { // APPEND_NON_CONFLICT
        const existing = await repo.getCourses(p.targetTableId);
        const clean = p.courses.filter((inc: CourseEntity): boolean =>
          !existing.some((ex: CourseEntity): boolean => coursesConflict(inc, ex)));
        if (clean.length === 0) { this.errorMsg = '没有可追加课程，全部与现有课表冲突'; return; }
        const tagged = clean.map((c: CourseEntity): CourseEntity => { c.tableId = p.targetTableId; return c; });
        await repo.insertCourses(tagged);
      }
      if (this.onImported) this.onImported();
      this.preview = null;
      this.showConfirm = false;
    } catch (e) {
      console.error('ImportSheet: applyImport failed', e);
      this.errorMsg = e instanceof Error ? e.message : String(e);
    } finally { this.loading = false; }
  }

  /** 唯一表名 — 对齐 uniqueImportedTableName (base.ifBlank { 默认 }) */
  private uniqueName(base: string, existing: string[]): string {
    const effective = base.trim() || '默认';
    if (existing.indexOf(effective) < 0) return effective || '默认1';
    let idx = 2;
    while (existing.indexOf(`${effective}${idx}`) >= 0 || existing.indexOf(`${effective}(${idx})`) >= 0) idx++;
    return `${effective}${idx}`;
  }

  build() {
    Stack() {
      if (!this.visible) {
        Blank();
      } else {
        Column() {
          this.SheetBody();
        }
        .width('100%')
        .backgroundColor(colors(this.isDark).surface)
        .borderRadius({ topLeft: 24, topRight: 24 });

        // 预览对话框
        if (this.preview) { this.PreviewDialog(); }
        // 二次确认对话框
        if (this.showConfirm) { this.ConfirmDialog(); }
      }
    }
    .width('100%').height('100%').backgroundColor('#40000000').alignContent(Alignment.Bottom);
  }

  // ════════════════ Sheet 主体 ════════════════
  @Builder
  SheetBody() {
    Column() {
      // Header — import_title + import_preview_sub
      Row() {
        Text('导入课表').fontSize(20).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface).layoutWeight(1);
        Image($r('sys.symbol.xmark')).width(24).height(24).fillColor(colors(this.isDark).onSurfaceVariant)
          .onClick(() => { if (this.onDismiss) this.onDismiss(); });
      }.padding(20);
      Text('先预览，再导入，不让课表被一把覆盖').fontSize(13)
        .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 20, bottom: 12 });

      // 教务直连 — import_jw
      this.MethodRow($r('sys.symbol.book'), '教务直连', () => { if (this.onJwImport) this.onJwImport(); });

      // 文本导入(可展开) — import_paste
      Row() {
        SymbolGlyph($r('sys.symbol.list_bullet')).fontSize(20).fontColor([colors(this.isDark).primary]);
        Text('粘贴课表文本').fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface).layoutWeight(1).margin({ left: 10 });
        Image(this.textExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
      }.padding(16).onClick(() => { this.textExpanded = !this.textExpanded; });

      if (this.textExpanded) {
        Column() {
          TextArea({ text: this.inputText, placeholder: '粘贴课表文本…' })
            .height(120).fontSize(13).padding(12)
            .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(12)
            .onChange((v: string) => { this.inputText = v; }).margin({ left: 16, right: 16 });
          if (this.errorMsg) {
            Text(this.errorMsg).fontSize(12).fontColor('#FF5252').padding({ left: 16, right: 16, top: 4 });
          }
          Button(this.loading ? '解析中…' : '预览导入')
            .width('90%').height(40).borderRadius(12).margin({ top: 8, bottom: 8 })
            .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
            .enabled(!this.loading && this.inputText.trim().length > 0)
            .onClick(() => this.buildPreview(this.inputText));
        }
      }

      // 文件导入 — import_file
      this.MethodRow($r('sys.symbol.folder'), '从文件导入', () => { this.importFile(); });

      // 支持格式说明 — import_supported_formats + 6 FormatRow
      Column() {
        Text('支持格式').fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(colors(this.isDark).onSurface).margin({ bottom: 6 });
        this.FormatRow('WakeUp 分享文本', '【来自WakeUp课程表】开头');
        this.FormatRow('WakeUp JSON', '导出文件 .json');
        this.FormatRow('ICS 日历', '可从学校教务处导出');
        this.FormatRow('CSV 文件', '含表头的 .csv，逗号分隔');
        this.FormatRow('HTML 表格', '<table> 形式，识别表头后逐行解析');
        this.FormatRow('纯文本', '一行一课，制表符分隔');
      }
      .width('100%').padding(14).margin(16).borderRadius(16)
      .backgroundColor(colors(this.isDark).surfaceContainer);
    }
  }

  @Builder
  MethodRow(icon: Resource, label: string, onClick: () => void) {
    Row() {
      SymbolGlyph(icon).fontSize(20).fontColor([colors(this.isDark).primary]);
      Text(label).fontSize(15).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface).layoutWeight(1).margin({ left: 10 });
      Image($r('sys.symbol.chevron_right')).width(16).height(16).fillColor(colors(this.isDark).outlineVariant);
    }.padding(16).onClick(onClick);
  }

  @Builder
  FormatRow(name: string, desc: string) {
    Row() {
      Text('•').fontSize(12).fontColor(colors(this.isDark).primary).margin({ right: 8 });
      Text(name).fontSize(12).fontWeight(FontWeight.Medium)
        .fontColor(colors(this.isDark).onSurface).width(100);
      Text(desc).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
    }.width('100%').margin({ top: 3, bottom: 3 });
  }

  // ════════════════ 预览对话框(含指标卡+冲突列表) ════════════════
  @Builder
  PreviewDialog() {
    Column() {
      Column() {
        Text('导入预览').fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        if (this.preview!.targetTableId === 0) {
          Text('（将作为新课表创建）').fontSize(12).fontColor(colors(this.isDark).primary).padding({ left: 16, bottom: 8 });
        } else {
          Text(`目标课表：${this.preview!.targetTableName}`).fontSize(12)
            .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, bottom: 8 });
        }

        // 指标卡行 — import_courses / import_conflicts / import_appendable
        Row({ space: 8 }) {
          this.MetricCard('导入课程', `${this.preview!.courses.length}`,
            colors(this.isDark).primaryContainer, colors(this.isDark).onPrimaryContainer);
          if (this.preview!.targetTableId > 0) {
            this.MetricCard('冲突课程', `${this.preview!.conflicts.length}`,
              this.preview!.conflicts.length > 0 ? '#FFE1DE' : colors(this.isDark).secondaryContainer,
              this.preview!.conflicts.length > 0 ? '#8C1D18' : colors(this.isDark).onSecondaryContainer);
            this.MetricCard('可追加', `${this.preview!.courses.length - this.preview!.conflicts.length}`,
              colors(this.isDark).tertiaryContainer, colors(this.isDark).onTertiaryContainer);
          }
        }.width('100%').padding({ left: 16, right: 16 });

        // 信息卡 — 表名/日期/建议 (import_table_name / import_start_date / import_suggestion)
        Column() {
          this.InfoRow('导入后课表名', this.preview!.sourceName);
          this.InfoRow('学期开始日期', this.preview!.startDate);
          if (this.preview!.targetTableId > 0) {
            this.InfoRow('建议', this.preview!.conflicts.length === 0
              ? '没有冲突，可直接追加或覆盖'
              : `发现 ${this.preview!.conflicts.length} 门冲突课程。建议导入为新课表，或仅追加无冲突部分。`);
          }
        }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
         .backgroundColor(colors(this.isDark).surfaceContainer);

        // 冲突详情 — take(3) + import_conflict_more
        if (this.preview!.conflicts.length > 0) {
          Column() {
            Text('冲突课程').fontSize(13).fontWeight(FontWeight.Medium)
              .fontColor(colors(this.isDark).onSurface).margin({ bottom: 4 });
            ForEach(this.preview!.conflicts.slice(0, 3), (cf: CourseConflict, idx: number) => {
              Text(`• ${cf.incoming.courseName} ↔ ${cf.existing.courseName}（${DateUtils.chineseDay(cf.incoming.day)} ${this.conflictNodeLabel(cf.incoming)}）`)
                .fontSize(11).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }, (cf: CourseConflict, idx: number) => `cf-${idx}-${cf.incoming.id}`);
            if (this.preview!.conflicts.length > 3) {
              Text(`还有 ${this.preview!.conflicts.length - 3} 条冲突未展开`).fontSize(11)
                .fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
            }
          }.width('100%').padding(14).margin({ left: 16, right: 16, top: 8 }).borderRadius(16)
           .backgroundColor(colors(this.isDark).surfaceContainer);
        }

        // 操作按钮 — import_as_new / import_append_only / import_overwrite
        Column({ space: 8 }) {
          if (this.preview!.targetTableId === 0) {
            Button('导入为新课表')
              .width('100%').height(42).borderRadius(14)
              .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
              .onClick(() => this.chooseMode(ImportApplyMode.NEW_TABLE));
          } else {
            Row({ space: 8 }) {
              Button('仅追加无冲突')
                .layoutWeight(1).height(42).borderRadius(14)
                .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
                .onClick(() => this.chooseMode(ImportApplyMode.APPEND_NON_CONFLICT));
              Button('导入为新课表')
                .layoutWeight(1).height(42).borderRadius(14)
                .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
                .onClick(() => this.chooseMode(ImportApplyMode.NEW_TABLE));
            }.width('100%');
            Button('⚠ 覆盖当前（谨慎）')
              .width('100%').height(42).borderRadius(14)
              .fontColor(colors(this.isDark).error)
              .backgroundColor(Color.Transparent)
              .border({ width: 1, color: colors(this.isDark).error })
              .onClick(() => this.chooseMode(ImportApplyMode.REPLACE_CURRENT));
          }
          Button('取消').width('100%').backgroundColor('transparent')
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .onClick(() => { this.preview = null; });
        }.padding(16);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center)
    .onClick(() => { this.preview = null; });
  }

  @Builder
  MetricCard(label: string, value: string, bg: string, fg: string) {
    Column() {
      Text(label).fontSize(10).fontColor(fg);
      Text(value).fontSize(22).fontWeight(FontWeight.Bold).fontColor(fg).margin({ top: 2 });
    }.layoutWeight(1).padding({ top: 12, bottom: 12, left: 10, right: 10 })
     .borderRadius(16).backgroundColor(bg).alignItems(HorizontalAlign.Start);
  }

  /** Android PreviewInfoRow — 标签+值 */
  @Builder
  InfoRow(label: string, value: string) {
    Column() {
      Text(label).fontSize(10).fontColor(colors(this.isDark).onSurfaceVariant);
      Text(value).fontSize(13).fontColor(colors(this.isDark).onSurface).margin({ top: 2 });
    }.alignItems(HorizontalAlign.Start).margin({ top: 4, bottom: 4 });
  }

  /** Android conflict 条目里的 shortNodeString — ownTime 显示时间,否则「N-M节」 */
  private conflictNodeLabel(c: CourseEntity): string {
    if (c.ownTime && (c.startTime ?? '') !== '' && (c.endTime ?? '') !== '') {
      return `${c.startTime}-${c.endTime}`;
    }
    return `${c.startNode}-${c.startNode + c.step - 1}节`;
  }

  // ════════════════ 二次确认对话框(表名+日期+节次编辑) ════════════════
  @Builder
  ConfirmDialog() {
    Column() {
      Column() {
        Text('导入前确认').fontSize(18).fontWeight(FontWeight.Bold).padding(16);
        Text('先确认学期开始日期和每节时间，不然当前周次会一直不准。').fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, bottom: 12 });

        // 表名 — import_table_name
        Text('导入后课表名').fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16 });
        TextInput({ text: this.confirmedTableName, placeholder: '课表名称' })
          .width('88%').fontSize(13).margin({ top: 4 })
          .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(10)
          .onChange((v: string) => { this.confirmedTableName = v; });

        // 起始日期 — import_week_start
        Text('第一周从哪天开始').fontSize(12)
          .fontColor(colors(this.isDark).onSurfaceVariant).padding({ left: 16, top: 12 });
        TextInput({ text: this.confirmedStartDate, placeholder: 'yyyy-MM-dd' })
          .width('88%').fontSize(13).margin({ top: 4 })
          .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(10)
          .onChange((v: string) => { this.confirmedStartDate = v; });

        // 节次时间编辑
        Text('节次时间').fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant)
          .padding({ left: 16, top: 12, bottom: 4 });
        Scroll() {
          Column() {
            ForEach(this.confirmedTimeRows, (row: TimeSlotRow, idx: number) => {
              Row({ space: 8 }) {
                Text(`第${row.node}节`).fontSize(12).fontColor(colors(this.isDark).onSurface).width(48);
                TextInput({ text: row.start, placeholder: '08:00' })
                  .width(80).fontSize(12)
                  .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(8)
                  .onChange((v: string) => {
                    const next: TimeSlotRow[] = this.confirmedTimeRows.slice();
                    next[idx] = new TimeSlotRow(row.node, v, row.end);
                    this.confirmedTimeRows = next;
                  });
                Text('-').fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
                TextInput({ text: row.end, placeholder: '08:45' })
                  .width(80).fontSize(12)
                  .backgroundColor(colors(this.isDark).surfaceContainerLow).borderRadius(8)
                  .onChange((v: string) => {
                    const next: TimeSlotRow[] = this.confirmedTimeRows.slice();
                    next[idx] = new TimeSlotRow(row.node, row.start, v);
                    this.confirmedTimeRows = next;
                  });
              }.width('100%').padding({ left: 16, right: 16, top: 3, bottom: 3 });
            }, (row: TimeSlotRow) => `slot-${row.node}`);
          }.width('100%');
        }.height(220).scrollBar(BarState.Off);

        if (this.confirmError) {
          Text(this.confirmError).fontSize(12).fontColor('#FF5252').padding({ left: 16, top: 8 });
        }
        if (this.errorMsg) {
          Text(this.errorMsg).fontSize(12).fontColor('#FF5252').padding({ left: 16, top: 4 });
        }

        Row() {
          Button('返回').backgroundColor('transparent').fontColor(colors(this.isDark).onSurfaceVariant)
            .onClick(() => { this.showConfirm = false; });
          Button(this.loading ? '导入中...' : '确认导入')
            .backgroundColor(colors(this.isDark).primary).fontColor('#FFF')
            .margin({ left: 12 })
            .enabled(!this.loading)
            .onClick(() => this.applyImport());
        }.width('100%').padding(16).justifyContent(FlexAlign.End);
      }.backgroundColor(colors(this.isDark).surface).borderRadius(16).width('92%')
       .hitTestBehavior(HitTestMode.Block);
    }
    .width('100%').height('100%').backgroundColor('#66000000').justifyContent(FlexAlign.Center);
  }
}

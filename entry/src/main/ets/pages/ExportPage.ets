/**
 * ExportPage — 导出课表
 *
 * 对齐 Android ExportScreen.kt (751L) 的真实能力, 但只显示鸿蒙端真正能用的项。
 *
 * 保留:
 *   - 选表(课表 / 独立作息表)
 *   - Sleepy 原生格式文件导出(sleepy-v1 文本, 走 parser/SleepyNativeExporter.ets)
 *   - Sleepy 原生格式分享文本(复制到剪贴板)
 *   - WakeUp 兼容 JSON 文件导出 / 分享文本
 *   - ICS 日历文件导出
 *   - 作息表单独导出(原生分享文本 / JSON 文件)
 *   - 添加到系统日历(选日历 / 选时间范围 / 提醒 / 第 1 节闹钟 / 预览 / 删除已导入日程)
 *
 * 不做(鸿蒙端做不到或没有等价物, 入口整个去掉, 不放假按钮):
 *   - 小爱音箱导出: Android 端是 voiceassist:// 深度跳转, 鸿蒙端没有这个协议。
 *
 * 文件导出全部走 picker.DocumentViewPicker 让用户自己选保存位置,
 * 不再写沙箱 filesDir(用户在那儿找不到文件)。
 */
import { router, promptAction } from '@kit.ArkUI';
import { common, abilityAccessCtrl } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { picker, fileIo } from '@kit.CoreFileKit';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { CalendarImportDialog } from '../components/CalendarImportDialog';
import {
  CALENDAR_PERMISSIONS,
  SystemCalendarManager,
  hasCalendarPermissions
} from '../utils/SystemCalendarManager';
import { exportWakeUpJson, exportWakeUpShareText, exportIcs } from '../parser/ScheduleExporter';
import {
  exportNativeFile,
  exportNativeShareText,
  exportPeriodTableJson,
  exportPeriodTableShareText,
  PeriodTableExport as PeriodTableExportModel
} from '../parser/SleepyNativeExporter';

/** 导出目标类型 */
enum ExportTargetKind {
  TIMETABLE = 0,
  PERIOD_TABLE = 1
}

/** 两位补零 */
function pad2(n: number): string {
  if (n < 10) {
    return `0${n}`;
  }
  return `${n}`;
}

/** Android stamp(): yyyyMMdd_HHmmss */
function exportStamp(): string {
  const d: Date = new Date();
  const y: string = String(d.getFullYear());
  const mo: string = pad2(d.getMonth() + 1);
  const da: string = pad2(d.getDate());
  const h: string = pad2(d.getHours());
  const mi: string = pad2(d.getMinutes());
  const s: string = pad2(d.getSeconds());
  return `${y}${mo}${da}_${h}${mi}${s}`;
}

/** 文件名安全化: 去掉路径分隔符与控制字符 */
function safeFileName(raw: string): string {
  let out: string = '';
  for (let i = 0; i < raw.length; i++) {
    const ch: string = raw.charAt(i);
    if (ch === '/' || ch === '\\' || ch === ':' || ch === '*' || ch === '?' ||
      ch === '"' || ch === '<' || ch === '>' || ch === '|') {
      continue;
    }
    out += ch;
  }
  if (out.trim().length === 0) {
    return 'sleepy';
  }
  return out.trim();
}

@Entry
@Component
struct ExportPage {
  @State tables: TimeTableEntity[] = [];
  @State selectedTableId: number = 0;
  @State periodTables: PeriodTableEntity[] = [];
  @State selectedPeriodTableId: number = 0;
  @State courses: CourseEntity[] = [];
  @State courseCount: number = 0;
  @State targetKind: ExportTargetKind = ExportTargetKind.TIMETABLE;
  @State loaded: boolean = false;
  @State errorMessage: string = '';
  /** 是否显示"添加到系统日历"配置弹窗 */
  @State showCalendarImport: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private repo: ScheduleRepository | null = null;

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      this.tables = await this.repo.getAllTables();
      this.periodTables = await this.repo.getAllPeriodTables();
      const def: TimeTableEntity | undefined = this.tables.find((t: TimeTableEntity) => t.isDefault);
      const first: TimeTableEntity | undefined = def ?? this.tables[0];
      if (first !== undefined) {
        this.selectedTableId = first.id;
        await this.loadCourses();
      }
      if (this.periodTables.length > 0) {
        this.selectedPeriodTableId = this.periodTables[0].id;
      }
      this.loaded = true;
    } catch (e) {
      console.error('ExportPage: load failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
    }
  }

  private async loadCourses(): Promise<void> {
    if (!this.repo || this.selectedTableId === 0) {
      this.courses = [];
      this.courseCount = 0;
      return;
    }
    this.courses = await this.repo.getCourses(this.selectedTableId);
    this.courseCount = new Set(this.courses.map((c: CourseEntity) => c.courseName)).size;
  }

  private currentTable(): TimeTableEntity | null {
    const hit: TimeTableEntity | undefined =
      this.tables.find((t: TimeTableEntity) => t.id === this.selectedTableId);
    return hit ?? null;
  }

  private currentPeriodTable(): PeriodTableEntity | null {
    const hit: PeriodTableEntity | undefined =
      this.periodTables.find((p: PeriodTableEntity) => p.id === this.selectedPeriodTableId);
    return hit ?? null;
  }

  private currentTableName(): string {
    const table: TimeTableEntity | null = this.currentTable();
    return table === null ? '' : table.name;
  }

  private currentTableStartDate(): string {
    const table: TimeTableEntity | null = this.currentTable();
    return table === null ? '' : table.startDate;
  }

  private selectTable(id: number): void {
    this.selectedTableId = id;
    this.loadCourses();
  }

  private selectPeriodTable(id: number): void {
    this.selectedPeriodTableId = id;
  }

  private switchTarget(kind: ExportTargetKind): void {
    this.targetKind = kind;
  }

  // ── 系统日历导入 ────────────────────────────────────────────────

  /**
   * 打开"添加到系统日历"配置弹窗。
   *
   * 权限状态机(对齐 Android ExportScreen 的 calendarPermissionLauncher):
   *   已授权 → 直接打开配置弹窗
   *   未授权 → 发起系统授权请求; 授权结果里再实际校验,
   *             已授权则打开弹窗, 未授权则留在本页(不弹任何二次提示, 下次点击重试)
   */
  private async openCalendarImport(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    if (!hasCalendarPermissions(ctx)) {
      try {
        const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
        await atManager.requestPermissionsFromUser(ctx, CALENDAR_PERMISSIONS);
      } catch (e) {
        console.error('ExportPage: request calendar permission failed', e);
      }
      // 授权回调后复查一次(用户在系统弹窗里可能已授权)
      if (!hasCalendarPermissions(ctx)) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_calendar_perm_denied_hm')) });
        return;
      }
    }
    // 载入当前课表的课程再打开(与 Android loadCoursesForCurrentTarget 一致)
    await this.loadCourses();
    this.showCalendarImport = true;
  }

  // ── 文件落盘 / 剪贴板 ────────────────────────────────────────────────

  /**
   * 让用户选保存位置, 把内容写进去。
   * picker.DocumentViewPicker.save 返回的是用户选定的文档 URI, 用 fileIo 写入。
   */
  private async saveExportFile(fileName: string, content: string): Promise<void> {
    try {
      const documentPicker: picker.DocumentViewPicker =
        new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
      const options: picker.DocumentSaveOptions = { newFileNames: [fileName] };
      const uris: string[] = await documentPicker.save(options);
      if (uris.length === 0) {
        return;
      }
      const file: fileIo.File = fileIo.openSync(uris[0],
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      fileIo.closeSync(file.fd);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_saved_file', fileName)) });
    } catch (e) {
      console.error('ExportPage: saveExportFile failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_save_failed')) });
    }
  }

  /**
   * 分享文本 = 复制到系统剪贴板。
   * 鸿蒙端没有"直接把文本丢给系统分享面板"的通用 API(pasteboard 才是标准路径),
   * 所以这里如实提示"已复制到剪贴板", 不谎称已调起分享面板。
   */
  private copyExportText(content: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createPlainTextData(content);
      pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_copied_to_clipboard')) });
    } catch (e) {
      console.error('ExportPage: copyExportText failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_copy_failed')) });
    }
  }

  // ── 具体导出动作 ────────────────────────────────────────────────────

  private async doExportNativeFile(): Promise<void> {
    const table: TimeTableEntity | null = this.currentTable();
    if (table === null) return;
    const content: string = exportNativeFile(table.name, table.startDate, table.maxWeek,
      table.nodesPerDay, table.timeJson, this.courses, null,
      table.importSourceJson, table.jwSchoolSourceJson);
    const fileName: string = `sleepy_${safeFileName(table.name)}_${exportStamp()}.sleepy`;
    await this.saveExportFile(fileName, content);
  }

  private doShareNativeText(): void {
    const table: TimeTableEntity | null = this.currentTable();
    if (table === null) return;
    const content: string = exportNativeShareText(table.name, table.startDate, table.maxWeek,
      table.nodesPerDay, table.timeJson, this.courses, null,
      table.importSourceJson, table.jwSchoolSourceJson);
    this.copyExportText(content);
  }

  private async doExportWakeUpFile(): Promise<void> {
    const table: TimeTableEntity | null = this.currentTable();
    if (table === null) return;
    const fileName: string = `sleepy_${safeFileName(table.name)}_${exportStamp()}.json`;
    await this.saveExportFile(fileName, exportWakeUpJson(table, this.courses));
  }

  private doShareWakeUpText(): void {
    const table: TimeTableEntity | null = this.currentTable();
    if (table === null) return;
    this.copyExportText(exportWakeUpShareText(table, this.courses));
  }

  private async doExportIcsFile(): Promise<void> {
    const table: TimeTableEntity | null = this.currentTable();
    if (table === null) return;
    const fileName: string = `sleepy_${safeFileName(table.name)}_${exportStamp()}.ics`;
    await this.saveExportFile(fileName, exportIcs(table, this.courses));
  }

  private buildPeriodExport(): PeriodTableExportModel | null {
    const pt: PeriodTableEntity | null = this.currentPeriodTable();
    if (pt === null) return null;
    return new PeriodTableExportModel(pt.id, pt.name, pt.nodesPerDay, pt.timeJson);
  }

  private doSharePeriodText(): void {
    const model: PeriodTableExportModel | null = this.buildPeriodExport();
    if (model === null) return;
    this.copyExportText(exportPeriodTableShareText(model));
  }

  private async doExportPeriodJson(): Promise<void> {
    const model: PeriodTableExportModel | null = this.buildPeriodExport();
    if (model === null) return;
    const pt: PeriodTableEntity | null = this.currentPeriodTable();
    if (pt === null) return;
    const fileName: string = `sleepy_${safeFileName(pt.name)}_${exportStamp()}.json`;
    await this.saveExportFile(fileName, exportPeriodTableJson(model));
  }

  // ── UI ──────────────────────────────────────────────────────────────

  build() {
    Column() {
      Row() {
        Image($r('sys.symbol.chevron_left'))
          .width(24).height(24).fillColor(colors(this.isDark).onBackground)
          .onClick(() => router.back());
        Text($r('app.string.pg_export_title_short'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onBackground)
          .margin({ left: 8 });
      }.width('100%').padding(16);

      if (!this.loaded) {
        Column() {
          Text($r('app.string.pg_loading')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
      } else if (this.tables.length === 0 && this.periodTables.length === 0) {
        Column() {
          Text($r('app.string.export_no_table')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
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

            Column() {
              Text($r('app.string.pg_export_target')).fontSize(15).fontWeight(FontWeight.Bold)
                .fontColor(colors(this.isDark).onSurface);
              if (this.tables.length > 0) {
                this.TargetOption($r('app.string.pg_target_table'), $r('app.string.pg_target_table_sub'),
                  this.targetKind === ExportTargetKind.TIMETABLE, () => {
                    this.switchTarget(ExportTargetKind.TIMETABLE);
                  });
              }
              if (this.periodTables.length > 0) {
                this.TargetOption($r('app.string.edit_table_time_slots'), $r('app.string.pg_target_period_sub'),
                  this.targetKind === ExportTargetKind.PERIOD_TABLE, () => {
                    this.switchTarget(ExportTargetKind.PERIOD_TABLE);
                  });
              }
            }.width('100%').padding(16).borderRadius(20)
             .backgroundColor(colors(this.isDark).surfaceContainer);

            if (this.targetKind === ExportTargetKind.TIMETABLE) {
              this.TimetableSection();
            } else {
              this.PeriodTableSection();
            }
          }
          .width('100%').padding({ left: 16, right: 16, bottom: 32 });
        }
        .layoutWeight(1).width('100%').scrollBar(BarState.Off);
      }

      // ── 添加到系统日历 配置弹窗 ──
      if (this.showCalendarImport) {
        CalendarImportDialog({
          table: this.currentTable() ?? new TimeTableEntity(),
          courses: this.courses,
          isDark: this.isDark,
          onDismiss: () => { this.showCalendarImport = false; }
        });
      }
    }
    .width('100%').height('100%').backgroundColor(colors(this.isDark).background);
  }

  @Builder TimetableSection() {
    Column({ space: 12 }) {
      Column() {
        Text($r('app.string.pg_pick_table')).fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface);
        ForEach(this.tables, (table: TimeTableEntity) => {
          Row() {
            Column() {
              Text(table.name).fontSize(15)
                .fontColor(this.selectedTableId === table.id
                  ? colors(this.isDark).primary : colors(this.isDark).onSurface);
              Text(table.isDefault ? $r('app.string.pg_default_table_badge') : $r('app.string.export_start_date', table.startDate))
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

      Column() {
        Text(this.currentTableName())
          .fontSize(16).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onPrimaryContainer);
        Text($r('app.string.pg_course_count_start', this.courseCount, this.currentTableStartDate()))
          .fontSize(14).fontColor(colors(this.isDark).onPrimaryContainer)
          .margin({ top: 4 });
      }.width('100%').padding(20).borderRadius(20)
       .backgroundColor(colors(this.isDark).primaryContainer)
       .alignItems(HorizontalAlign.Start);

      Column() {
        this.ExportItem('code', $r('app.string.pg_native_file_title'),
          $r('app.string.pg_native_file_sub'), () => {
            this.doExportNativeFile();
          });
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
        this.ExportItem('share', $r('app.string.pg_native_share_title'),
          $r('app.string.pg_native_share_sub'), () => {
            this.doShareNativeText();
          });
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
        this.ExportItem('code', $r('app.string.export_json_title'),
          $r('app.string.pg_wakeup_json_sub'), () => {
            this.doExportWakeUpFile();
          });
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
        this.ExportItem('share', $r('app.string.format_wakeup_share'),
          $r('app.string.pg_wakeup_share_sub'), () => {
            this.doShareWakeUpText();
          });
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
        this.ExportItem('calendar', $r('app.string.export_ics_title'),
          $r('app.string.pg_ics_sub'), () => {
            this.doExportIcsFile();
          });
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
        this.ExportItem('calendar', $r('app.string.calendar_import_title'),
          $r('app.string.calendar_import_subtitle'), () => {
            this.openCalendarImport();
          });
      }
      .width('100%').borderRadius(20)
      .backgroundColor(colors(this.isDark).surfaceContainer);
    }.width('100%');
  }

  @Builder PeriodTableSection() {
    Column({ space: 12 }) {
      Column() {
        Text($r('app.string.pg_pick_period_table')).fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface);
        ForEach(this.periodTables, (pt: PeriodTableEntity) => {
          Row() {
            Column() {
              Text(pt.name).fontSize(15)
                .fontColor(this.selectedPeriodTableId === pt.id
                  ? colors(this.isDark).primary : colors(this.isDark).onSurface);
              Text($r('app.string.period_table_nodes_count', pt.nodesPerDay)).fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant);
            }.layoutWeight(1).alignItems(HorizontalAlign.Start);
            if (this.selectedPeriodTableId === pt.id) {
              Text('✓').fontSize(16).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
            }
          }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 })
           .onClick(() => { this.selectPeriodTable(pt.id); });
        }, (pt: PeriodTableEntity) => `pt-${pt.id}`);
      }.width('100%').padding(16).borderRadius(20)
       .backgroundColor(colors(this.isDark).surfaceContainer);

      Column() {
        this.ExportItem('share', $r('app.string.pg_period_share_text'), $r('app.string.pg_period_share_text_sub'), () => {
          this.doSharePeriodText();
        });
        Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant).opacity(0.5);
        this.ExportItem('code', $r('app.string.pg_period_json'), $r('app.string.pg_period_json_sub'), () => {
          this.doExportPeriodJson();
        });
      }
      .width('100%').borderRadius(20)
      .backgroundColor(colors(this.isDark).surfaceContainer);
    }.width('100%');
  }

  @Builder TargetOption(label: ResourceStr, subtitle: ResourceStr, selected: boolean, onClick: () => void) {
    Row() {
      Column() {
        Text(label).fontSize(15)
          .fontColor(selected ? colors(this.isDark).primary : colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant);
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      if (selected) {
        Text('✓').fontSize(16).fontColor(colors(this.isDark).primary).fontWeight(FontWeight.Bold);
      }
    }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 }).onClick(onClick);
  }

  @Builder ExportItem(icon: string, title: ResourceStr, subtitle: ResourceStr, onClick: () => void) {
    Row() {
      Row() {
        if (icon === 'code') {
          Image($r('sys.symbol.doc_text')).width(20).height(20).fillColor(colors(this.isDark).primary);
        } else if (icon === 'share') {
          Image($r('sys.symbol.share')).width(20).height(20).fillColor(colors(this.isDark).primary);
        } else {
          Image($r('sys.symbol.calendar')).width(20).height(20).fillColor(colors(this.isDark).primary);
        }
      }.width(44).height(44).borderRadius(12)
       .backgroundColor(colors(this.isDark).primary)
       .opacity(0.12)
       .justifyContent(FlexAlign.Center);

      Column() {
        Text(title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(colors(this.isDark).onSurface);
        Text(subtitle).fontSize(12).fontColor(colors(this.isDark).onSurfaceVariant).margin({ top: 2 });
      }.layoutWeight(1).margin({ left: 16 }).alignItems(HorizontalAlign.Start);
    }
    .width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
    .onClick(onClick);
  }
}

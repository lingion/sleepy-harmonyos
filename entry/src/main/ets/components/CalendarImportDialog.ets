/**
 * CalendarImportDialog — 添加到系统日历 配置弹窗
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/ui/screen/mine/CalendarImportDialog.kt (403L)
 *
 * 功能一一对齐 Android:
 *   1. 列出可写日历, 选中目标日历(记住选择)
 *   2. 导入范围三选一: 未来 7 天 / 未来 1 个月 / 本学期剩余课程
 *   3. 「应用调课安排」开关(仅当该课表有调课数据时才显示)
 *   4. 「为课程添加普通日历提醒」开关 + 提前分钟数输入
 *   5. 「第 1 节课程尝试使用闹钟提醒」开关 + 提前分钟数输入 + 免责说明
 *   6. 「生成导入预览」→ 列出前 8 条 + 计数 + 跳过计数 + 二次确认提示
 *   7. 「确认导入」→ 二次确认弹窗 → 写入日历 → 结果统计
 *   8. 「删除 Sleepy 导入的课程(N)」→ 确认弹窗 → 逐条核对删除
 *   9. 忙状态转圈 + 「确定 / 取消」按钮
 *
 * ── 平台差异(必须让调用方知晓) ──────────────────────────────
 *
 * A. 【闹钟】鸿蒙 calendarManager 没有系统日历闹钟能力
 *    (见 utils/SystemCalendarManager.ets 头注释), 故第 1 节闹钟改由
 *    utils/CalendarAlarmScheduler.ets 用 reminderAgentManager 排本地闹钟。
 *    排闹钟失败会计入结果里的「闹钟降级」, 与 Android 口径一致。
 *
 * B. 【调课】鸿蒙端没有 Android 那份「放假日→补班日」映射数据
 *    (见 utils/HolidayRules.ets 头注释), 故本弹窗不显示「应用调课安排」开关
 *    —— 显示一个恒空转的开关就是"做了但用不了"。
 *    等鸿蒙端补上调课映射后, 把下面的 hasTransfers 判定接回去即可。
 *
 * C. 【权限】Android 由 ExportScreen 负责申请 READ/WRITE_CALENDAR 后再打开本弹窗。
 *    鸿蒙同理: 调用方(ExportPage)应先 requestPermissionsFromUser 再打开本弹窗。
 *    本弹窗内部仍会复查权限, 没权限时显示说明而不是空白。
 *
 * 用法(参考 pages/ExportPage.ets):
 *   if (this.showCalendarImport) {
 *     CalendarImportDialog({
 *       table: this.selectedTable,
 *       courses: this.courses,
 *       isDark: this.isDark,
 *       onDismiss: () => { this.showCalendarImport = false; }
 *     });
 *   }
 */

import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { colors } from '../theme/Theme';
import { DialogActionButtons } from './DialogActionButtons';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CalendarImportRecordEntity } from '../model/CalendarImportRecordData';
import {
  CalendarImportOptions,
  CalendarImportPreview,
  CalendarImportPreviewRow,
  CalendarImportRange,
  CalendarImportResult,
  SystemCalendarInfo,
  SystemCalendarManager,
  calendarRangeLabel,
  hasCalendarPermissions
} from '../utils/SystemCalendarManager';
import {
  getCalendarImportRange,
  getCalendarReminderMinutes,
  getCalendarTargetId,
  getCalendarFirstAlarmMinutes,
  isCalendarApplyTransfers,
  isCalendarFirstAlarmEnabled,
  setCalendarApplyTransfers,
  setCalendarFirstAlarmEnabled,
  setCalendarFirstAlarmMinutes,
  setCalendarImportRange,
  setCalendarReminderMinutes,
  setCalendarTargetId
} from '../utils/CalendarPrefs';
import { CalendarAlarmScheduler } from '../utils/CalendarAlarmScheduler';
import { getHolidayTransfers } from '../utils/AppPrefs';

// ─── 常量 ────────────────────────────────────────────────────

/** 预览最多列出几条 — 对齐 Android p.rows.take(8) */
const PREVIEW_MAX_ROWS: number = 8;

/** 提醒分钟数输入最多几位 — 对齐 Android value.take(3) */
const MINUTES_INPUT_MAX_LEN: number = 3;

/** 导入范围选项(显示顺序同 Android CalendarImportRange.entries) */
const RANGE_OPTIONS: CalendarImportRange[] = [
  CalendarImportRange.NEXT_WEEK,
  CalendarImportRange.NEXT_MONTH,
  CalendarImportRange.SEMESTER
];

/** 下拉未选中项字体 */
const SELECT_OPTION_FONT: Font = { size: 14 };

/** 下拉选中项字体 */
const SELECT_SELECTED_FONT: Font = { size: 14, weight: FontWeight.Medium };

@Component
export struct CalendarImportDialog {
  /** 目标课表 */
  @Prop table: TimeTableEntity = new TimeTableEntity();
  /** 该课表的课程 */
  @Prop courses: CourseEntity[] = [];
  /** 深色模式 */
  @Prop isDark: boolean = false;
  /** 关闭回调 */
  onDismiss?: () => void;

  // ─── 状态 ──────────────────────────────────────────────
  /** 可写日历列表 */
  @State calendars: SystemCalendarInfo[] = [];
  /** 选中的日历 id */
  @State selectedCalendarId: number = -1;
  /** 导入范围 */
  @State range: CalendarImportRange = CalendarImportRange.NEXT_WEEK;
  /** 是否应用调课 — 开关行见 build 区 (对齐 Android CalendarImportDialog.kt:196-205) */
  @State transfersEnabled: boolean = false;
  /** 有无调休映射 — 对齐 Android CalendarImportDialog.kt:195 hasTransfers (有才显示开关行) */
  @State hasTransfers: boolean = false;
  /** 是否加普通提醒 */
  @State reminderEnabled: boolean = true;
  /** 普通提醒提前分钟数(字符串, 与 Android 一致用字符串存) */
  @State reminderMinutes: string = '15';
  /** 是否给第 1 节排闹钟 */
  @State alarmEnabled: boolean = false;
  /** 闹钟提前分钟数 */
  @State alarmMinutes: string = '60';
  /** 预览结果 */
  @State preview: CalendarImportPreview | null = null;
  /** 导入结果 */
  @State result: CalendarImportResult | null = null;
  /** 本课表由 Sleepy 管理的日历事件数 */
  @State managedCount: number = 0;
  /** 是否显示二次确认弹窗 */
  @State showFinalConfirm: boolean = false;
  /** 是否显示删除确认弹窗 */
  @State showDeleteConfirm: boolean = false;
  /** 删除结果文案 */
  @State deleteResult: string = '';
  /** 忙状态 */
  @State busy: boolean = false;
  /** 权限不足提示 */
  @State permissionDenied: boolean = false;

  private manager: SystemCalendarManager | null = null;
  private repo: ScheduleRepository | null = null;
  private alarmScheduler: CalendarAlarmScheduler | null = null;
  private context: common.UIAbilityContext | null = null;

  // ─── 生命周期 ──────────────────────────────────────────

  aboutToAppear(): void {
    this.context = getContext(this) as common.UIAbilityContext;
    this.manager = new SystemCalendarManager(this.context);
    this.alarmScheduler = new CalendarAlarmScheduler(this.context);

    // 初始值从偏好读 — 对齐 Android remember { AppPrefs.getXxx(context) }
    this.selectedCalendarId = getCalendarTargetId(this.context);
    this.range = getCalendarImportRange(this.context);
    this.transfersEnabled = isCalendarApplyTransfers(this.context);
    // 有无调休映射 — 对齐 Android CalendarImportDialog.kt:195 (remember(table.id))
    this.hasTransfers = getHolidayTransfers(this.context, this.table.id).length > 0;
    const reminder: number | null = getCalendarReminderMinutes(this.context);
    this.reminderEnabled = reminder !== null;
    this.reminderMinutes = String(reminder === null ? 15 : reminder);
    this.alarmEnabled = isCalendarFirstAlarmEnabled(this.context);
    this.alarmMinutes = String(getCalendarFirstAlarmMinutes(this.context));

    this.reloadCalendars();
  }

  // ─── 数据 ──────────────────────────────────────────────

  private async reloadCalendars(): Promise<void> {
    if (this.context === null || this.manager === null) return;
    this.permissionDenied = !hasCalendarPermissions(this.context);
    const list: SystemCalendarInfo[] = await this.manager.writableCalendars();
    this.calendars = list;
    // 选中的日历不在列表里 → 换成第一个 — 对齐 Android reloadCalendars
    let stillThere: boolean = false;
    for (const info of list) {
      if (info.id === this.selectedCalendarId) {
        stillThere = true;
        break;
      }
    }
    if (!stillThere) {
      if (list.length > 0) {
        this.selectedCalendarId = list[0].id;
        setCalendarTargetId(this.context, this.selectedCalendarId);
      } else {
        this.selectedCalendarId = -1;
      }
    }
    await this.refreshManagedCount();
  }

  private async ensureRepo(): Promise<ScheduleRepository | null> {
    if (this.repo !== null) return this.repo;
    if (this.context === null) return null;
    try {
      this.repo = new ScheduleRepository(await SleepyDatabase.init(this.context));
      return this.repo;
    } catch (e) {
      console.error('CalendarImportDialog: init repo failed', e);
      return null;
    }
  }

  private async refreshManagedCount(): Promise<void> {
    const repo: ScheduleRepository | null = await this.ensureRepo();
    if (repo === null) return;
    try {
      const records: CalendarImportRecordEntity[] = await repo.getCalendarImportRecords(this.table.id);
      this.managedCount = records.length;
    } catch (e) {
      console.error('CalendarImportDialog: load records failed', e);
      this.managedCount = 0;
    }
  }

  /** 当前选项 — 对齐 Android currentOptions() */
  private currentOptions(): CalendarImportOptions {
    let reminder: number | null = null;
    if (this.reminderEnabled) {
      const parsed: number = parseInt(this.reminderMinutes, 10);
      reminder = isNaN(parsed) ? 15 : Math.min(999, Math.max(0, parsed));
    }
    let alarm: number = 60;
    const parsedAlarm: number = parseInt(this.alarmMinutes, 10);
    alarm = isNaN(parsedAlarm) ? 60 : Math.min(999, Math.max(0, parsedAlarm));

    return new CalendarImportOptions({
      calendarId: this.selectedCalendarId,
      range: this.range,
      applyHolidayTransfers: this.transfersEnabled,
      reminderMinutes: reminder,
      firstPeriodAlarmEnabled: this.alarmEnabled,
      firstPeriodAlarmMinutes: alarm
    });
  }

  // ─── 交互 ──────────────────────────────────────────────

  private selectCalendar(info: SystemCalendarInfo): void {
    this.selectedCalendarId = info.id;
    if (this.context !== null) {
      setCalendarTargetId(this.context, info.id);
    }
    this.preview = null;
  }

  private selectRange(range: CalendarImportRange): void {
    this.range = range;
    if (this.context !== null) {
      setCalendarImportRange(this.context, range);
    }
    this.preview = null;
  }

  private toggleTransfers(enabled: boolean): void {
    this.transfersEnabled = enabled;
    if (this.context !== null) {
      setCalendarApplyTransfers(this.context, enabled);
    }
    this.preview = null;
  }

  private toggleReminder(enabled: boolean): void {
    this.reminderEnabled = enabled;
    if (this.context !== null) {
      setCalendarReminderMinutes(this.context, enabled ? this.parseReminder() : null);
    }
    this.preview = null;
  }

  private parseReminder(): number {
    const parsed: number = parseInt(this.reminderMinutes, 10);
    return isNaN(parsed) ? 15 : Math.min(999, Math.max(0, parsed));
  }

  private changeReminder(value: string): void {
    // 只保留数字, 最多三位 — 对齐 Android value.filter(Char::isDigit).take(3)
    let digits: string = '';
    for (let i = 0; i < value.length; i++) {
      const ch: string = value.charAt(i);
      if (ch >= '0' && ch <= '9') digits += ch;
    }
    this.reminderMinutes = digits.slice(0, MINUTES_INPUT_MAX_LEN);
    if (this.context !== null) {
      setCalendarReminderMinutes(this.context, this.parseReminder());
    }
    this.preview = null;
  }

  private toggleAlarm(enabled: boolean): void {
    this.alarmEnabled = enabled;
    if (this.context !== null) {
      setCalendarFirstAlarmEnabled(this.context, enabled);
    }
    this.preview = null;
  }

  private parseAlarm(): number {
    const parsed: number = parseInt(this.alarmMinutes, 10);
    return isNaN(parsed) ? 60 : Math.min(999, Math.max(0, parsed));
  }

  private changeAlarm(value: string): void {
    let digits: string = '';
    for (let i = 0; i < value.length; i++) {
      const ch: string = value.charAt(i);
      if (ch >= '0' && ch <= '9') digits += ch;
    }
    this.alarmMinutes = digits.slice(0, MINUTES_INPUT_MAX_LEN);
    if (this.context !== null) {
      setCalendarFirstAlarmMinutes(this.context, this.parseAlarm());
    }
    this.preview = null;
  }

  /** 生成预览 — 对齐 Android 的 buildPreview 点击分支 */
  private async generatePreview(): Promise<void> {
    if (this.manager === null || this.context === null) return;
    this.busy = true;
    try {
      const options: CalendarImportOptions = this.currentOptions();
      setCalendarTargetId(this.context, options.calendarId);
      this.preview = this.manager.buildPreview(this.table, this.courses, options);
      this.result = null;
    } catch (e) {
      console.error('CalendarImportDialog: buildPreview failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_preview_failed')) });
    }
    this.busy = false;
  }

  /** 真正写入日历 — 对齐 Android 的 import 调用 */
  private async doImport(): Promise<void> {
    if (this.manager === null || this.context === null) return;
    const repo: ScheduleRepository | null = await this.ensureRepo();
    if (repo === null) return;

    this.busy = true;
    try {
      const options: CalendarImportOptions = this.currentOptions();
      const records: CalendarImportRecordEntity[] = await repo.getCalendarImportRecords(this.table.id);
      const batchId: string = `${Date.now()}-${Math.floor(Math.random() * 100000)}`;

      const outcome: CalendarImportResult = await this.manager.import(
        this.table, this.courses, options, batchId, records,
        async (record: CalendarImportRecordEntity): Promise<void> => {
          if (record.id > 0 && record.eventId <= 0) {
            // 孤儿记录(事件已被删) → 删记录
            await repo.deleteCalendarImportRecord(record.id);
            return;
          }
          await repo.upsertCalendarImportRecord(record);
        });

      // 第 1 节闹钟: 鸿蒙走本地 reminderAgentManager
      if (options.firstPeriodAlarmEnabled && this.alarmScheduler !== null) {
        const alarmRows: CalendarImportPreviewRow[] = this.preview === null
          ? [] : this.preview.rows.filter((row: CalendarImportPreviewRow): boolean => row.firstPeriodAlarm);
        const dates: string[] = [];
        for (const row of alarmRows) {
          dates.push(row.date);
        }
        const scheduled: number = await this.alarmScheduler.schedule(
          this.table, this.courses, options.firstPeriodAlarmMinutes, dates);
        // 排不下的部分算降级 — 对齐 Android 的 alarmFallback 语义
        outcome.alarmFallback += Math.max(0, dates.length - scheduled);
      }

      this.result = outcome;
      this.preview = null;
      await this.refreshManagedCount();
    } catch (e) {
      console.error('CalendarImportDialog: import failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_calendar_write_failed')) });
    }
    this.busy = false;
  }

  /** 删除 Sleepy 导入的课程 — 对齐 Android deleteManagedForTable */
  private async deleteManaged(): Promise<void> {
    if (this.manager === null) return;
    const repo: ScheduleRepository | null = await this.ensureRepo();
    if (repo === null) return;

    this.busy = true;
    try {
      const records: CalendarImportRecordEntity[] = await repo.getCalendarImportRecords(this.table.id);
      const outcome = await this.manager.deleteManagedForTable(
        records,
        async (recordId: number): Promise<void> => {
          await repo.deleteCalendarImportRecord(recordId);
        });
      this.deleteResult = getContext(this).resourceManager.getStringSync($r('app.string.calendar_delete_result', outcome.deleted, outcome.skippedEdited, outcome.missing));
      await this.refreshManagedCount();
    } catch (e) {
      console.error('CalendarImportDialog: delete failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.cmp_delete_failed')) });
    }
    this.busy = false;
  }

  // ─── 展示辅助 ──────────────────────────────────────────

  /** 当前选中的日历显示名 */
  private selectedCalendarLabel(): string {
    for (const info of this.calendars) {
      if (info.id === this.selectedCalendarId) return info.label();
    }
    return getContext(this).resourceManager.getStringSync($r('app.string.calendar_choose_target'));
  }

  /** 预览行文本 — 对齐 Android 的 "${row.date}  ${row.start}–${row.end}  ${row.courseName}${labels}" */
  private previewRowText(row: CalendarImportPreviewRow): string {
    let labels: string = '';
    if (row.transferred) labels += getContext(this).resourceManager.getStringSync($r('app.string.cmp_cal_adjusted_suffix'));
    if (row.firstPeriodAlarm) labels += getContext(this).resourceManager.getStringSync($r('app.string.cmp_cal_alarm_suffix'));
    return `${row.date}  ${row.start}–${row.end}  ${row.courseName}${labels}`;
  }

  /** 结果摘要 — 对齐 Android calendar_result_summary */
  private resultSummary(outcome: CalendarImportResult): string {
    return getContext(this).resourceManager.getStringSync($r('app.string.cmp_import_stats_1', outcome.inserted, outcome.updated, outcome.unchanged)) +
      getContext(this).resourceManager.getStringSync($r('app.string.cmp_import_stats_2', outcome.skippedEdited, outcome.skippedInvalidTime)) +
      getContext(this).resourceManager.getStringSync($r('app.string.cmp_import_stats_3', outcome.alarmFallback, outcome.errors));
  }

  private dismiss(): void {
    if (this.onDismiss) {
      this.onDismiss();
    }
  }

  // ─── UI ────────────────────────────────────────────────

  @Builder
  RangeRow(label: string, selected: boolean) {
    Row() {
      Radio({ value: label, group: 'calendar_range' })
        .checked(selected)
        .onChange((checked: boolean): void => {
          if (checked) {
            const picked: CalendarImportRange | undefined = RANGE_OPTIONS.find(
              (r: CalendarImportRange): boolean => calendarRangeLabel(r) === label);
            if (picked !== undefined) this.selectRange(picked);
          }
        })
        .width(22).height(22);

      Text(label)
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurface)
        .margin({ left: 8 })
        .layoutWeight(1)
        .onClick((): void => {
          const picked: CalendarImportRange | undefined = RANGE_OPTIONS.find(
            (r: CalendarImportRange): boolean => calendarRangeLabel(r) === label);
          if (picked !== undefined) this.selectRange(picked);
        });
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 });
  }

  @Builder
  ToggleRow(label: string, checked: boolean, onChange: (value: boolean) => void) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontColor(colors(this.isDark).onSurface)
        .layoutWeight(1);
      Toggle({ type: ToggleType.Switch, isOn: checked })
        .selectedColor(colors(this.isDark).primary)
        .width(46).height(26)
        .onChange((value: boolean): void => { onChange(value); });
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: 8, bottom: 8 });
  }

  @Builder
  MinutesField(label: string, value: string, onChange: (value: string) => void) {
    Column() {
      TextInput({ text: value, placeholder: label })
        .type(InputType.Number)
        .fontSize(15)
        .fontColor(colors(this.isDark).onSurface)
        .placeholderColor(colors(this.isDark).onSurfaceVariant)
        .backgroundColor(colors(this.isDark).surfaceContainerLowest)
        .borderRadius(12)
        .border({ width: 1, color: colors(this.isDark).outlineVariant })
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .width('100%')
        .maxLength(MINUTES_INPUT_MAX_LEN)
        .onChange((newValue: string): void => { onChange(newValue); });

      Text(getContext(this).resourceManager.getStringSync($r('app.string.unit_minutes')))
        .fontSize(12)
        .fontColor(colors(this.isDark).onSurfaceVariant)
        .width('100%')
        .textAlign(TextAlign.End)
        .margin({ top: 2 });
    }
    .width('100%')
    .margin({ top: 6 });
  }

  @Builder
  MainDialog() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩 — 点击空白等同「取消」
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => { this.dismiss(); });

      Column() {
        // 标题
        Text($r('app.string.calendar_import_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 20, left: 20, right: 20 });

        // 内容区
        Scroll() {
          Column({ space: 10 }) {
            if (this.permissionDenied) {
              Text($r('app.string.calendar_permission_denied'))
                .fontSize(14)
                .fontColor(colors(this.isDark).error)
                .width('100%')
                .padding(12)
                .borderRadius(14)
                .backgroundColor(colors(this.isDark).surfaceContainer);
            } else if (this.calendars.length === 0) {
              Text($r('app.string.calendar_no_writable_calendar'))
                .fontSize(14)
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .padding(12)
                .borderRadius(14)
                .backgroundColor(colors(this.isDark).surfaceContainer);
            } else {
              // 目标日历
              Text($r('app.string.calendar_target_label'))
                .fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');

              Select(this.calendarOptions())
                .selected(this.selectedCalendarIndex())
                .value(this.selectedCalendarLabel())
                .optionFont(SELECT_OPTION_FONT)
                .selectedOptionFont(SELECT_SELECTED_FONT)
                .fontColor(colors(this.isDark).onSurface)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(14)
                .border({ width: 1, color: colors(this.isDark).outlineVariant })
                .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                .width('100%')
                .onSelect((index: number, value: string): void => {
                  const picked: SystemCalendarInfo | undefined = this.calendars[index];
                  if (picked !== undefined) this.selectCalendar(picked);
                });

              Text($r('app.string.calendar_choose_target'))
                .fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');

              // 导入范围
              Column() {
                Text($r('app.string.calendar_range_label'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(colors(this.isDark).onSurface)
                  .width('100%')
                  .margin({ bottom: 4 });
                this.RangeRow(getContext(this).resourceManager.getStringSync($r('app.string.calendar_range_week')), this.range === CalendarImportRange.NEXT_WEEK);
                this.RangeRow(getContext(this).resourceManager.getStringSync($r('app.string.calendar_range_month')), this.range === CalendarImportRange.NEXT_MONTH);
                this.RangeRow(getContext(this).resourceManager.getStringSync($r('app.string.calendar_range_semester')), this.range === CalendarImportRange.SEMESTER);
              }
              .width('100%')
              .padding(12)
              .borderRadius(14)
              .backgroundColor(colors(this.isDark).surfaceContainer);

              // 调课映射开关 — 对齐 Android CalendarImportDialog.kt:196-205
              // (有映射才显示; 切换写偏好并作废预览)
              if (this.hasTransfers) {
                this.ToggleRow(getContext(this).resourceManager.getStringSync($r('app.string.calendar_apply_transfers')), this.transfersEnabled,
                  (value: boolean): void => { this.toggleTransfers(value); });
              }

              // 普通提醒
              this.ToggleRow(getContext(this).resourceManager.getStringSync($r('app.string.calendar_normal_reminder')), this.reminderEnabled,
                (value: boolean): void => { this.toggleReminder(value); });

              if (this.reminderEnabled) {
                this.MinutesField(getContext(this).resourceManager.getStringSync($r('app.string.calendar_minutes_before')), this.reminderMinutes,
                  (value: string): void => { this.changeReminder(value); });
              }

              // 第 1 节闹钟
              this.ToggleRow(getContext(this).resourceManager.getStringSync($r('app.string.calendar_first_period_alarm')), this.alarmEnabled,
                (value: boolean): void => { this.toggleAlarm(value); });

              if (this.alarmEnabled) {
                Text($r('app.string.calendar_first_period_scope'))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%');

                this.MinutesField(getContext(this).resourceManager.getStringSync($r('app.string.calendar_alarm_minutes_before')), this.alarmMinutes,
                  (value: string): void => { this.changeAlarm(value); });

                Text($r('app.string.calendar_alarm_disclaimer'))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).error)
                  .width('100%');
              }

              // 生成预览
              Button($r('app.string.calendar_preview_action'))
                .fontSize(15)
                .fontColor(colors(this.isDark).onPrimary)
                .backgroundColor(this.selectedCalendarId >= 0 && !this.busy
                  ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHigh)
                .borderRadius(14)
                .width('100%')
                .enabled(this.selectedCalendarId >= 0 && !this.busy)
                .onClick((): void => { this.generatePreview(); });

              // 预览结果
              if (this.preview !== null) {
                Column({ space: 5 }) {
                  Text($r('app.string.calendar_preview_count', this.preview.rows.length))
                    .fontSize(14).fontWeight(FontWeight.Medium)
                    .fontColor(colors(this.isDark).onSurface)
                    .width('100%');

                  if (this.preview.skippedInvalidTime > 0) {
                    Text($r('app.string.calendar_invalid_skipped', this.preview.skippedInvalidTime))
                      .fontSize(12)
                      .fontColor(colors(this.isDark).onSurfaceVariant)
                      .width('100%');
                  }

                  ForEach(this.preview.rows.slice(0, PREVIEW_MAX_ROWS),
                    (row: CalendarImportPreviewRow, index: number) => {
                      Text(this.previewRowText(row))
                        .fontSize(12)
                        .fontColor(colors(this.isDark).onSurfaceVariant)
                        .width('100%');
                    },
                    (row: CalendarImportPreviewRow, index: number): string => `${row.date}-${row.start}-${index}`);

                  if (this.preview.rows.length > PREVIEW_MAX_ROWS) {
                    Text($r('app.string.calendar_more_rows', this.preview.rows.length - PREVIEW_MAX_ROWS))
                      .fontSize(12)
                      .fontColor(colors(this.isDark).onSurfaceVariant)
                      .width('100%');
                  }

                  Text($r('app.string.calendar_second_confirm_warning'))
                    .fontSize(12)
                    .fontColor(colors(this.isDark).error)
                    .width('100%');

                  Button($r('app.string.calendar_confirm_import'))
                    .fontSize(15)
                    .fontColor(colors(this.isDark).onPrimary)
                    .backgroundColor(this.preview.rows.length > 0 && !this.busy
                      ? colors(this.isDark).primary : colors(this.isDark).surfaceContainerHigh)
                    .borderRadius(14)
                    .width('100%')
                    .enabled(this.preview.rows.length > 0 && !this.busy)
                    .onClick((): void => { this.showFinalConfirm = true; });
                }
                .width('100%')
                .padding(12)
                .borderRadius(14)
                .backgroundColor(colors(this.isDark).surfaceContainer);
              }

              // 导入结果
              if (this.result !== null) {
                Text(this.resultSummary(this.result))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%');
              }

              // 删除结果
              if (this.deleteResult.length > 0) {
                Text(this.deleteResult)
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%');
              }

              // 删除已导入课程
              if (this.managedCount > 0) {
                Button(getContext(this).resourceManager.getStringSync($r('app.string.calendar_delete_managed', this.managedCount)))
                  .fontSize(14)
                  .fontColor(colors(this.isDark).error)
                  .backgroundColor(Color.Transparent)
                  .borderRadius(12)
                  .width('100%')
                  .enabled(!this.busy)
                  .onClick((): void => { this.showDeleteConfirm = true; });
              }
            }

            if (this.busy) {
              LoadingProgress()
                .width(28).height(28)
                .color(colors(this.isDark).primary)
                .margin({ top: 4 });
            }
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 12, bottom: 12 });
        }
        .constraintSize({ maxHeight: 520 })
        .layoutWeight(1)
        .scrollBar(BarState.Off);

        // 底部按钮
        Row({ space: 12 }) {
          Button($r('app.string.cancel'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick((): void => { this.dismiss(); });

          Button($r('app.string.ok'))
            .fontSize(14)
            .fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick((): void => { this.dismiss(); });
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 20 });
      }
      .width('86%')
      .constraintSize({ maxHeight: 640 })
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  @Builder
  FinalConfirmDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => { this.showFinalConfirm = false; });

      Column() {
        Text($r('app.string.calendar_final_confirm_title'))
          .fontSize(17).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 20, left: 20, right: 20 });

        Text(getContext(this).resourceManager.getStringSync($r('app.string.calendar_final_confirm_body', this.preview !== null ? this.preview.rows.length : 0)))
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .width('100%')
          .padding({ top: 12, left: 20, right: 20 });

        // 按钮 — 对齐 Android CalendarImportDialog.kt:119-124 DialogActionButtons 用点
        // (该文件确认弹窗统一走共享按钮组件; 添加课程 = 普通确认 primary 色块)
        DialogActionButtons({
          confirmText: getContext(this).resourceManager.getStringSync($r('app.string.calendar_final_import_action')),
          onConfirm: (): void => {
            this.showFinalConfirm = false;
            this.doImport();
          },
          dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
          onDismiss: (): void => { this.showFinalConfirm = false; },
          confirmEnabled: !this.busy,
          isDark: this.isDark
        })
        .padding({ left: 20, right: 20, top: 16, bottom: 20 })
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  @Builder
  DeleteConfirmDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick((): void => { this.showDeleteConfirm = false; });

      Column() {
        Text($r('app.string.calendar_delete_confirm_title'))
          .fontSize(17).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 20, left: 20, right: 20 });

        Text($r('app.string.calendar_delete_confirm_body'))
          .fontSize(14)
          .fontColor(colors(this.isDark).onSurfaceVariant)
          .width('100%')
          .padding({ top: 12, left: 20, right: 20 });

        // 按钮 — 对齐 Android CalendarImportDialog.kt:119-124 DialogActionButtons 用点
        // (破坏性确认 = errorContainer, Android DialogActionButtons.kt:144-145)
        DialogActionButtons({
          confirmText: getContext(this).resourceManager.getStringSync($r('app.string.calendar_delete_action')),
          onConfirm: (): void => {
            this.showDeleteConfirm = false;
            this.deleteManaged();
          },
          dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
          onDismiss: (): void => { this.showDeleteConfirm = false; },
          destructive: true,
          confirmEnabled: !this.busy,
          isDark: this.isDark
        })
        .padding({ left: 20, right: 20, top: 16, bottom: 20 })
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  build() {
    Stack() {
      this.MainDialog();

      if (this.showFinalConfirm) {
        this.FinalConfirmDialog();
      }

      if (this.showDeleteConfirm) {
        this.DeleteConfirmDialog();
      }
    }
    .width('100%').height('100%');
  }

  // ─── Select 数据源 ─────────────────────────────────────

  /** 下拉选项文案 */
  private calendarOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    for (const info of this.calendars) {
      const option: SelectOption = { value: info.label() };
      out.push(option);
    }
    return out;
  }

  /** 下拉选中项下标 */
  private selectedCalendarIndex(): number {
    for (let i = 0; i < this.calendars.length; i++) {
      if (this.calendars[i].id === this.selectedCalendarId) return i;
    }
    return 0;
  }
}

/**
 * ExportPage — 导出课表
 *
 * 对齐 Android ExportScreen.kt (792L) @ b356e2349 的真实能力。
 *
 * 保留:
 *   - 选表(课表 / 独立作息表)
 *   - Sleepy 原生格式文件导出(sleepy-v1 文本, 走 parser/SleepyNativeExporter.ets)
 *   - 分享文本 = sleepy-v1 分享文本(系统分享面板, 失败回退剪贴板)
 *   - WakeUp 兼容 JSON 文件导出
 *   - ICS 日历文件导出
 *   - 作息表单独导出(原生文件 / JSON 文件, Android exportAndShare 语义)
 *   - 添加到系统日历(选日历 / 选时间范围 / 提醒 / 第 1 节闹钟 / 预览 / 删除已导入日程)
 *   - 小爱课程表一键导入(deepLink + startAbility, kt:746-792)
 *
 * 文件导出全部走 picker.DocumentViewPicker 让用户自己选保存位置,
 * 对应 Android exportAndShare 的 MediaStore Downloads 落盘; 落盘后再拉起
 * systemShare 文件分享面板, 失败回退分享文本(平台差异, 见 saveExportFile)。
 */
import { router, promptAction } from '@kit.ArkUI';
import { common, abilityAccessCtrl, PermissionRequestResult } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { AppPrefs } from '../utils/AppPrefs';
import {
  SleepyShapes,
  SleepyThemeContext,
  colors,
  STORAGE_KEY_IS_DARK,
  STORAGE_KEY_THEME
} from '../theme/Theme';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { CourseEntity, TimeTableEntity } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { CalendarImportDialog } from '../components/CalendarImportDialog';
import {
  SettingsGroupedList,
  SettingsLayout,
  SettingsListRow,
  SettingsPreferenceEntry,
  SettingsSection
} from '../components/SettingsLayout';
import { STORAGE_KEY_DOCK_THEME, DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS } from '../components/DockThemeSelector';
import {
  CALENDAR_PERMISSIONS,
  SystemCalendarManager,
  hasCalendarPermissions
} from '../utils/SystemCalendarManager';
import { exportWakeUpJson, exportIcs } from '../parser/ScheduleExporter';
import { getHolidayTransfers } from '../utils/AppPrefs';
import {
  exportNativeFile,
  exportNativeShareText,
  exportPeriodTableJson,
  exportPeriodTableShareText,
  PeriodTableExport as PeriodTableExportModel
} from '../parser/SleepyNativeExporter';
import { encodeScheduleLink } from '../parser/SleepyShareLinkCodec';
import { safeExportFileName, writeTextToUri } from '../parser/TransferFile';
import {
  buildXiaoaiPresetData,
  xiaoaiDeepLink,
  XiaoaiMissingPeriodTimeException
} from '../parser/XiaoaiPresetData';
import {
  dialogShellScrim, dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellBackground, dialogShellBlur,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap, dialogContentPadding,
  dialogActionsPadding
} from '../components/GlassDialogShell';
import { DialogActionButtons } from '../components/DialogActionButtons';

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

/** startAbility 找不到目标: 指定能力不存在 / 隐式匹配没有结果 (UIAbilityContext.d.ts) */
const ABILITY_NOT_EXIST: number = 16000001;
const ABILITY_NO_MATCH: number = 16000019;

/** 选择行参数 — ArkTS 显式 interface */
interface PickerRowParams {
  title: string;
  subtitle: ResourceStr;
  selected: boolean;
  onClick: () => void;
}

@Entry
@Component
struct ExportPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  @State tables: TimeTableEntity[] = [];
  @State selectedTableId: number = 0;
  @State periodTables: PeriodTableEntity[] = [];
  @State selectedPeriodTableId: number = 0;
  @State courses: CourseEntity[] = [];
  @State loaded: boolean = false;
  @State errorMessage: string = '';
  /** 是否显示"添加到系统日历"配置弹窗 */
  @State showCalendarImport: boolean = false;
  /** 返回键计数, 传给日历弹窗 */
  @State calendarBackSignal: number = 0;
  /** 是否显示课表/作息表展开框 — 对齐 Android showTablePicker */
  @State showTablePicker: boolean = false;
  /** 切换目标课表后课程尚未读完 — 对齐 Android loadedCourses == null 的副标题 */
  @State calendarCoursesPending: boolean = false;
  /** 当前默认课表 id — 选表框徽标, 导出选择不修改它 */
  @State currentScheduleId: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  private repo: ScheduleRepository | null = null;
  /** 内容区滚动偏移 — 驱动 SleepySubpageScaffold 顶栏滚动变色 (对应 Android nestedScroll 接线) */
  @State scrollY: number = 0;
  /** 内容区 Scroller — 在 onDidScroll 中回填 scrollY, 对齐已迁移子页惯例 */
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    // 提醒页转来时直接打开日历导入; 参数依赖当前路由栈顶, 必须在首个异步调用之前读
    const params: Record<string, Object> = (router.getParams() as Record<string, Object> | undefined) ?? {};
    const openImport: boolean = params['openCalendarImport'] === true;
    try {
      await AppPrefs.init(getContext(this));
      this.isDark = AppPrefs.isDarkMode();
      SleepyThemeContext.fromPrefs(this.isDark, AppPrefs.getThemeKey());
      const db: SleepyDatabase = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);
      this.tables = await this.repo.getAllTables();
      this.periodTables = await this.repo.getAllPeriodTables();
      // kt:112 effectiveId = exportTableId ?: state.selectedTableId;
      // state.selectedTableId 由 ScheduleViewModel.kt:373-383 决定: 偏好表优先 → 默认表 → 首表
      const prefId: number | null = AppPrefs.getCurrentTableId();
      const pref: TimeTableEntity | undefined = prefId === null
        ? undefined
        : this.tables.find((t: TimeTableEntity) => t.id === prefId);
      const def: TimeTableEntity | undefined = this.tables.find((t: TimeTableEntity) => t.isDefault);
      const first: TimeTableEntity | undefined = pref ?? def ?? this.tables[0];
      if (first !== undefined) {
        this.selectedTableId = first.id;
        this.currentScheduleId = first.id;
        await this.loadCourses();
      }
      this.loaded = true;
      if (openImport && this.selectedTableId !== 0) {
        this.openCalendarImport();
      }
    } catch (e) {
      console.error('ExportPage: load failed', e);
      this.errorMessage = e instanceof Error ? e.message : String(e);
      this.loaded = true;
    }
  }

  /** 返回键先关页内弹窗, 对齐 Android AlertDialog 的 onDismissRequest */
  onBackPress(): boolean {
    if (this.showTablePicker) {
      this.showTablePicker = false;
      return true;
    }
    if (this.showCalendarImport) {
      // 由弹窗自己处理: 先关内层确认框, 写入期间不关
      this.calendarBackSignal++;
      return true;
    }
    return false;
  }

  private async loadCourses(): Promise<void> {
    const tableId: number = this.selectedTableId;
    if (!this.repo || tableId === 0) {
      this.courses = [];
      this.calendarCoursesPending = false;
      return;
    }
    const rows: CourseEntity[] = await this.repo.getCourses(tableId);
    // 读取期间又切了课表: 这批课程不属于当前所选, 丢弃, 由后一次读取写回
    if (tableId !== this.selectedTableId) {
      return;
    }
    this.courses = rows;
    this.calendarCoursesPending = false;
  }

  /** 导出前确认 courses 就是当前所选课表的课程; 读取失败给出提示并返回 false */
  private async coursesReady(): Promise<boolean> {
    try {
      await this.loadCourses();
      return !this.calendarCoursesPending;
    } catch (e) {
      console.error('ExportPage: load courses failed', e);
      this.toastResource($r('app.string.export_failed'));
      return false;
    }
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

  private currentBoundPeriodTable(): PeriodTableEntity | null {
    const table: TimeTableEntity | null = this.currentTable();
    const boundId: number | null | undefined = table?.periodTableId;
    if (boundId === null || boundId === undefined || boundId === 0) {
      return null;
    }
    const hit: PeriodTableEntity | undefined =
      this.periodTables.find((p: PeriodTableEntity) => p.id === boundId);
    return hit ?? null;
  }

  private currentBoundPeriodExport(): PeriodTableExportModel | null {
    const period: PeriodTableEntity | null = this.currentBoundPeriodTable();
    if (period === null) {
      return null;
    }
    return new PeriodTableExportModel(period.id, period.name, period.nodesPerDay, period.timeJson);
  }

  /**
   * kt:116-118 hydratedTable — TimeTableEntity.hydratedWith(绑定作息表)
   * (TimeTableEntity.kt:89-94): 绑定存在时 nodesPerDay/timeJson/smartConfigJson
   * 以绑定表的当日生效值覆盖; 未绑定原样返回。
   * 所有课表导出与分享入口都用它: 原始 table 的兼容列在绑定作息表改动后不会回写,
   * 直接导出会带出过期节次时间。原生格式的 P 区块仍携带作息表基准时间。
   */
  private hydratedTable(): TimeTableEntity | null {
    const table: TimeTableEntity | null = this.currentTable();
    if (table === null) {
      return null;
    }
    const period: PeriodTableEntity | null = this.currentBoundPeriodTable();
    if (period === null) {
      return table;
    }
    return new TimeTableEntity({
      id: table.id,
      name: table.name,
      startDate: table.startDate,
      maxWeek: table.maxWeek,
      nodesPerDay: period.nodesPerDay,
      timeJson: period.effectiveTimeJson(),
      color: table.color,
      isDefault: table.isDefault,
      smartConfigJson: period.smartConfigJson,
      createdAt: table.createdAt,
      periodTableId: table.periodTableId,
      preBindSnapshotJson: table.preBindSnapshotJson,
      reminderEnabled: table.reminderEnabled,
      reminderOverride: table.reminderOverride,
      importSourceJson: table.importSourceJson,
      jwSchoolSourceJson: table.jwSchoolSourceJson,
      jwSchoolSourceVerified: table.jwSchoolSourceVerified
    });
  }

  private toastResource(resource: ResourceStr): void {
    promptAction.showToast({
      message: typeof resource === 'string' ? resource : getContext(this).resourceManager.getStringSync(resource)
    });
  }

  private xiaoaiErrorMessage(error: Object): ResourceStr {
    if (error instanceof XiaoaiMissingPeriodTimeException) {
      return getContext(this).resourceManager.getStringSync($r('app.string.export_xiaoai_missing_period_time').id, error.courseName, error.period);
    }
    return $r('app.string.export_xiaoai_invalid');
  }

  private async launchXiaoaiImport(): Promise<void> {
    if (!await this.coursesReady()) {
      return;
    }
    const table: TimeTableEntity | null = this.hydratedTable();
    if (table === null || this.courses.length === 0) {
      this.toastResource($r('app.string.export_xiaoai_empty'));
      return;
    }
    // kt:757-763 — build 失败(IllegalArgumentException)在 try 外单独映射错误文案
    let presetData: string;
    try {
      presetData = buildXiaoaiPresetData(table, this.courses, null);
    } catch (buildError) {
      this.toastResource(this.xiaoaiErrorMessage(buildError as Object));
      return;
    }
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      await ctx.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.default'],
        uri: xiaoaiDeepLink(presetData)
      });
      this.toastResource($r('app.string.export_xiaoai_launched'));
    } catch (error) {
      const caught: Object = error as Object;
      console.error('ExportPage: launch xiaoai failed', caught);
      const code: number = (error as BusinessError).code;
      if (code === ABILITY_NOT_EXIST || code === ABILITY_NO_MATCH) {
        this.toastResource($r('app.string.export_xiaoai_not_installed'));
        return;
      }
      // kt:778-781 SecurityException → export_failed; 拉起失败不再套 build 错误文案
      this.toastResource($r('app.string.export_failed'));
    }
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
    this.calendarCoursesPending = true;
    this.loadCourses().catch((e: Error): void => {
      // 保持未就绪状态: 真正导出时 coursesReady 会重读, 仍失败再提示
      console.error('ExportPage: load courses failed: ' + e.message);
    });
  }

  private selectPeriodTable(id: number): void {
    this.selectedTableId = 0;
    this.selectedPeriodTableId = id;
    this.courses = [];
    this.calendarCoursesPending = false;
  }

  /** 选回课表 — 清空作息表选择, 恢复课表模式 */
  private selectTimetable(id: number): void {
    this.selectedPeriodTableId = 0;
    this.selectTable(id);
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
        const result: PermissionRequestResult =
          await atManager.requestPermissionsFromUser(ctx, CALENDAR_PERMISSIONS);
        // 用户拒绝过之后系统不再弹授权框, 再点此项会毫无反应; 改为打开系统的权限设置面板
        const shown: boolean[] = result.dialogShownResults ?? [];
        if (!hasCalendarPermissions(ctx) && shown.length > 0 && shown.indexOf(true) < 0) {
          await atManager.requestPermissionOnSetting(ctx, CALENDAR_PERMISSIONS);
        }
      } catch (e) {
        console.error('ExportPage: request calendar permission failed', e);
      }
      // 授权回调后复查一次(用户在系统弹窗里可能已授权)
      if (!hasCalendarPermissions(ctx)) {
        // kt:157-164 拒绝 → 停留本页, 静默, 下次点击重试 (无任何 toast)
        return;
      }
    }
    // 载入当前课表的课程再打开(与 Android loadCoursesForCurrentTarget 一致)
    if (!await this.coursesReady()) {
      return;
    }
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
      writeTextToUri(uris[0], content);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.export_saved_to').id, fileName) });
      // kt:637-670 exportAndShare — 落盘成功后拉起文件分享面板(ACTION_SEND + chooser)。
      // 鸿蒙对应 systemShare uri 分享; 面板失败回退分享文件文本, 文件已保存的事实不变。
      await this.shareSavedFile(uris[0], fileName, content);
    } catch (e) {
      console.error('ExportPage: saveExportFile failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.export_failed')) });
    }
  }

  /** 文件分享 — utd 按扩展名映射 Android mime(text/plain / application/json / text/calendar) */
  private async shareSavedFile(uri: string, fileName: string, content: string): Promise<void> {
    try {
      let utd: string = uniformTypeDescriptor.UniformDataType.PLAIN_TEXT;
      if (fileName.endsWith('.json')) {
        utd = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension('.json');
      } else if (fileName.endsWith('.ics')) {
        utd = uniformTypeDescriptor.UniformDataType.ICS;
      }
      const record: systemShare.SharedRecord = {
        utd: utd,
        uri: uri,
        title: fileName
      };
      const data: systemShare.SharedData = new systemShare.SharedData(record);
      const controller: systemShare.ShareController = new systemShare.ShareController(data);
      await controller.show(getContext(this) as common.UIAbilityContext, {
        selectionMode: systemShare.SelectionMode.SINGLE,
        previewMode: systemShare.SharePreviewMode.DEFAULT
      });
    } catch (e) {
      console.error('ExportPage: shareSavedFile failed, falling back to text share', e);
      await this.copyExportText(content);
    }
  }

  /**
   * 分享文本 — 对齐 Android shareText: 调起系统分享面板并在返回后提示。
   * ShareKit 不可用(旧系统/非 HMS 设备)时回退复制到剪贴板, 不谎称已调起面板。
   */
  private async copyExportText(content: string): Promise<void> {
    try {
      const record: systemShare.SharedRecord = {
        utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
        content: content
      };
      const data: systemShare.SharedData = new systemShare.SharedData(record);
      const controller: systemShare.ShareController = new systemShare.ShareController(data);
      await controller.show(getContext(this) as common.UIAbilityContext, {
        selectionMode: systemShare.SelectionMode.SINGLE,
        previewMode: systemShare.SharePreviewMode.DEFAULT
      });
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.export_copied_hint')) });
    } catch (e) {
      console.error('ExportPage: system share failed, falling back to clipboard', e);
      try {
        const data: pasteboard.PasteData = pasteboard.createPlainTextData(content);
        await pasteboard.getSystemPasteboard().setData(data);
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_copied_to_clipboard')) });
      } catch (inner) {
        console.error('ExportPage: copyExportText failed', inner);
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_copy_failed')) });
      }
    }
  }

  /** 直接写剪贴板, 不走系统分享面板 — 分享网页预览链接专用(#520), 对齐
   * ShareScheduleSheet.shareWebLink/copyText 同款直接复制语义, 不是"先弹分享面板失败才兜底"。 */
  private async copyLinkText(content: string): Promise<void> {
    try {
      const data: pasteboard.PasteData = pasteboard.createPlainTextData(content);
      await pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_copied_to_clipboard')) });
    } catch (e) {
      console.error('ExportPage: copyLinkText failed', e);
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_copy_failed')) });
    }
  }

  // ── 具体导出动作 ────────────────────────────────────────────────────

  private async doExportNativeFile(): Promise<void> {
    if (!await this.coursesReady()) return;
    const table: TimeTableEntity | null = this.hydratedTable();
    if (table === null) return;
    const content: string = exportNativeFile(table.name, table.startDate, table.maxWeek,
      table.nodesPerDay, table.timeJson, this.courses, this.currentBoundPeriodExport(),
      table.importSourceJson, table.jwSchoolSourceJson);
    const fileName: string = `sleepy_${safeExportFileName(table.name)}_${exportStamp()}.sleepy`;
    await this.saveExportFile(fileName, content);
  }

  private async doShareNativeText(): Promise<void> {
    if (!await this.coursesReady()) return;
    const table: TimeTableEntity | null = this.hydratedTable();
    if (table === null) return;
    const content: string = exportNativeShareText(table.name, table.startDate, table.maxWeek,
      table.nodesPerDay, table.timeJson, this.courses, null,
      table.importSourceJson, table.jwSchoolSourceJson);
    await this.copyExportText(content);
  }

  private async doShareWebLink(): Promise<void> {
    if (!await this.coursesReady()) {
      return;
    }
    // kt:295-314 — target = hydratedTable ?: table, boundPeriod 仍取原始绑定
    const table: TimeTableEntity | null = this.hydratedTable();
    if (table === null) {
      return;
    }
    let link: string;
    try {
      const boundPeriod: PeriodTableExportModel | null = this.currentBoundPeriodExport();
      link = await encodeScheduleLink(
        table.name, table.startDate, table.maxWeek, table.nodesPerDay,
        table.timeJson, this.courses, boundPeriod
      );
    } catch (e) {
      console.error('ExportPage: encodeScheduleLink failed', e);
      this.toastResource($r('app.string.share_link_generate_failed'));
      return;
    }
    // 写剪贴板的成败由 copyLinkText 自己提示
    await this.copyLinkText(link);
  }

  private async doExportWakeUpFile(): Promise<void> {
    if (!await this.coursesReady()) return;
    const table: TimeTableEntity | null = this.hydratedTable();
    if (table === null) return;
    const fileName: string = `sleepy_${safeExportFileName(table.name)}_${exportStamp()}.json`;
    await this.saveExportFile(fileName, exportWakeUpJson(table, this.courses));
  }

  private async doExportIcsFile(): Promise<void> {
    if (!await this.coursesReady()) return;
    const table: TimeTableEntity | null = this.hydratedTable();
    if (table === null) return;
    const fileName: string = `sleepy_${safeExportFileName(table.name)}_${exportStamp()}.ics`;
    await this.saveExportFile(fileName,
      exportIcs(table, this.courses, getHolidayTransfers(getContext(this), table.id)));
  }

  private buildPeriodExport(): PeriodTableExportModel | null {
    const pt: PeriodTableEntity | null = this.currentPeriodTable();
    if (pt === null) return null;
    return new PeriodTableExportModel(pt.id, pt.name, pt.nodesPerDay, pt.timeJson);
  }

  /** kt:248-264 — 作息表原生项 = exportAndShare(sleepy_名_stamp.sleepy, text/plain) */
  private async doExportPeriodNativeFile(): Promise<void> {
    const model: PeriodTableExportModel | null = this.buildPeriodExport();
    if (model === null) return;
    const fileName: string = `sleepy_${safeExportFileName(model.name)}_${exportStamp()}.sleepy`;
    await this.saveExportFile(fileName, exportPeriodTableShareText(model));
  }

  private async doExportPeriodJson(): Promise<void> {
    const model: PeriodTableExportModel | null = this.buildPeriodExport();
    if (model === null) return;
    const pt: PeriodTableEntity | null = this.currentPeriodTable();
    if (pt === null) return;
    const fileName: string = `sleepy_${safeExportFileName(pt.name)}_${exportStamp()}.json`;
    await this.saveExportFile(fileName, exportPeriodTableJson(model));
  }

  // ── UI ──────────────────────────────────────────────────────────────

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: $r('app.string.export_title'),
          onBack: (): void => { router.back(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); }
        })
      }
      .width('100%').height('100%');

      // ── 课表/作息表展开框 ──
      if (this.showTablePicker) {
        this.TablePickerDialog();
      }

      // ── 添加到系统日历 配置弹窗 ──
      // kt:519-525 — CalendarImportDialog(table = hydratedTable)
      if (this.showCalendarImport && this.hydratedTable() !== null) {
        CalendarImportDialog({
          table: this.hydratedTable() as TimeTableEntity,
          courses: this.courses,
          isDark: this.isDark,
          backSignal: this.calendarBackSignal,
          onDismiss: () => { this.showCalendarImport = false; }
        });
      }
    }
    .width('100%').height('100%');
  }

  @Builder
  PageBody() {
    if (!this.loaded) {
      Column() {
        Text($r('app.string.pg_loading')).fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
      }
      .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center);
    } else if (this.tables.length === 0 && this.periodTables.length === 0) {
      Column() {
        Text(this.errorMessage.length > 0 ? this.errorMessage : $r('app.string.export_no_table'))
          .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant).textAlign(TextAlign.Center);
      }
      .width('100%').padding({ left: 16, right: 16 }).layoutWeight(1).justifyContent(FlexAlign.Center);
    } else {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.errorMessage.length > 0) {
            Text(this.errorMessage).fontSize(13)
              .fontColor(colors(this.isDark).onErrorContainer).padding(12).width('100%')
              .borderRadius(16).backgroundColor(colors(this.isDark).errorContainer);
          }

          if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
            this.GlassInfoRow();
          } else {
            this.InfoCard();
          }

          if (this.selectedPeriodTableId > 0) {
            this.PeriodTableSection();
          } else if (this.currentTable() !== null) {
            this.TimetableSection();
          }
        }
        .width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 });
      }
      .align(Alignment.TopStart)
      .layoutWeight(1).width('100%').scrollBar(BarState.Off)
      .onDidScroll((): void => {
        this.scrollY = this.scroller.currentOffset().yOffset;
      });
    }
  }

  private infoTitle(): string {
    return this.selectedPeriodTableId > 0 ? (this.currentPeriodTable()?.name ?? '') : this.currentTableName();
  }

  private infoSubtitle(): string {
    const rm = getContext(this).resourceManager;
    if (this.selectedPeriodTableId > 0) {
      return rm.getStringSync($r('app.string.period_tables_title')) + ' · ' +
        rm.getStringSync($r('app.string.period_table_nodes_count').id, this.currentPeriodTable()?.nodesPerDay ?? 0);
    }
    return rm.getStringSync($r('app.string.export_course_count').id, this.courses.length) + ' · ' +
      rm.getStringSync($r('app.string.export_start_date').id, this.currentTableStartDate());
  }

  /** kt:192-207 — 液态玻璃样式的目标卡是分组列表里的一行; 行组件只在挂载时读文案, 用内容作键重挂 */
  @Builder GlassInfoRow() {
    SettingsGroupedList() {
      ForEach([`${this.infoTitle()}\n${this.infoSubtitle()}`], (_key: string) => {
        SettingsListRow({
          title: this.infoTitle(),
          subtitle: this.infoSubtitle(),
          onActivated: (): void => { this.showTablePicker = true; },
          hasOnClick: true,
          showTopSeparator: false
        });
      }, (key: string) => key);
    }
  }

  @Builder InfoCard() {
    Column() {
      Row() {
        Text(this.infoTitle())
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(16).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onPrimaryContainer)
          .layoutWeight(1);
        Image($r('app.media.ic_expand_more')).width(24).height(24)
          .fillColor(colors(this.isDark).onPrimaryContainer);
      }.width('100%').alignItems(VerticalAlign.Center);
      Text(this.infoSubtitle())
        .fontSize(14).fontColor(colors(this.isDark).onPrimaryContainer)
        .margin({ top: 4 });
    }
    .width('100%').padding(20).borderRadius(SleepyShapes.large)
    .backgroundColor(colors(this.isDark).primaryContainer)
    .alignItems(HorizontalAlign.Start)
    .onClick((): void => { this.showTablePicker = true; });
  }

  @Builder TimetableSection() {
    // kt:286/:396 settingsSection — SettingsLayout.kt:539-550:
    // Column.padding(top = first ? 0 : sectionGap-cardGap = 12), 标题自带 bottom8。
    // 父 Column space 12(cardGap) + 分区 top 12 = 分区总距 24, 标题与卡间 8。
    Column({ space: SettingsLayout.cardGap }) {
      SettingsSection({
        title: $r('app.string.settings_export_sharing'),
        first: true,
        content: (): void => { this.SharingGroup(); }
      });
      SettingsSection({
        title: $r('app.string.settings_export_calendar_assistants'),
        content: (): void => { this.CalendarAssistantsGroup(); }
      });
    }.width('100%');
  }

  @Builder SharingGroup() {
    SettingsGroupedList() {
      this.ExportItem('link', $r('app.string.export_web_link_title'),
        $r('app.string.export_web_link_subtitle'), false, (): void => { this.doShareWebLink(); });
      this.ExportItem('star', $r('app.string.settings_export_native_file_title'),
        $r('app.string.settings_export_native_file_sub'), true, (): void => { this.doExportNativeFile(); });
      this.ExportItem('share', $r('app.string.export_share_title'),
        $r('app.string.export_share_subtitle'), true, (): void => { this.doShareNativeText(); });
      this.ExportItem('code', $r('app.string.export_json_title'),
        $r('app.string.export_json_subtitle'), true, (): void => { this.doExportWakeUpFile(); });
    }
  }

  @Builder CalendarAssistantsGroup() {
    SettingsGroupedList() {
      // 行组件的副标题只在挂载时读取, 所以用分支重挂, 不能只换参数
      if (this.calendarCoursesPending && this.selectedTableId !== this.currentScheduleId) {
        this.ExportItem('calendar', $r('app.string.calendar_import_title'),
          $r('app.string.calendar_import_loading'), false, (): void => { this.openCalendarImport(); });
      } else {
        this.ExportItem('calendar', $r('app.string.calendar_import_title'),
          $r('app.string.calendar_import_subtitle'), false, (): void => { this.openCalendarImport(); });
      }
      this.ExportItem('calendar', $r('app.string.export_ics_title'),
        $r('app.string.export_ics_subtitle'), true, (): void => { this.doExportIcsFile(); });
      this.ExportItem('smart_toy', $r('app.string.export_xiaoai_title'),
        $r('app.string.export_xiaoai_subtitle'), true, (): void => {
          this.launchXiaoaiImport();
        });
    }
  }

  @Builder PeriodTableSection() {
    Column() {
      SettingsGroupedList() {
        this.ExportItem('star', $r('app.string.period_table_share_native_title'),
          $r('app.string.period_table_share_native_sub'), false, (): void => { this.doExportPeriodNativeFile(); });
        this.ExportItem('code', $r('app.string.period_table_share_json_title'),
          $r('app.string.period_table_share_json_sub'), true, (): void => { this.doExportPeriodJson(); });
      }
    }
  }

  @Builder TablePickerDialog() {
    Column() {
      Column() {
        // 标题、内边距、圆角与底色走共享弹窗壳, 两种界面风格一致
        Column() {
          Text($r('app.string.export_pick_table'))
            .fontSize(dialogTitleFontSize(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .lineHeight(dialogTitleLineHeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontWeight(dialogTitleWeight(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ bottom: dialogTitleGap(this.dockTheme === DOCK_THEME_LIQUID_GLASS) });
          Scroll() {
            Column({ space: 2 }) {
              ForEach(this.tables, (table: TimeTableEntity) => {
                this.PickerRow({ title: table.name,
                  subtitle: table.id === this.currentScheduleId ? $r('app.string.export_current_table_badge') : '',
                  selected: this.selectedPeriodTableId === 0 && table.id === this.selectedTableId,
                  onClick: (): void => {
                    this.selectTimetable(table.id);
                    this.showTablePicker = false;
                  } });
              }, (table: TimeTableEntity) => `picker-table-${table.id}`);
              if (this.periodTables.length > 0) {
                Row().width('100%').height(0.5).backgroundColor(colors(this.isDark).outlineVariant)
                  .margin({ top: 8, bottom: 8 });
              }
              ForEach(this.periodTables, (pt: PeriodTableEntity) => {
                this.PickerRow({ title: pt.name, subtitle: $r('app.string.period_tables_title'),
                  selected: this.selectedPeriodTableId === pt.id,
                  onClick: (): void => {
                    this.selectPeriodTable(pt.id);
                    this.showTablePicker = false;
                  } });
              }, (pt: PeriodTableEntity) => `picker-period-${pt.id}`);
            }.width('100%');
          }
          .align(Alignment.TopStart).constraintSize({ maxHeight: 360 }).width('100%').scrollBar(BarState.Off).flexShrink(1);
        }
        .width('100%')
        .padding(dialogContentPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
        .flexShrink(1);
        Column() {
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.cancel').id),
            onConfirm: (): void => { this.showTablePicker = false; },
            isDark: this.isDark
          });
        }
        .width('100%')
        .padding(dialogActionsPadding(this.dockTheme === DOCK_THEME_LIQUID_GLASS));
      }
      .width(dialogShellWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .constraintSize({ maxWidth: dialogShellMaxWidth(this.dockTheme === DOCK_THEME_LIQUID_GLASS), maxHeight: '90%' })
      .margin({ left: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0, right: this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 24 : 0 })
      .borderRadius(dialogShellRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .backgroundColor(dialogShellBackground(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
      .backgroundBlurStyle(dialogShellBlur(this.dockTheme === DOCK_THEME_LIQUID_GLASS))
      .onClick((): void => {});
    }
    .width('100%').height('100%').backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark)).justifyContent(FlexAlign.Center)
    .onClick((): void => { this.showTablePicker = false; });
  }

  @Builder PickerRow($$: PickerRowParams) {
    Row() {
      Column({ space: SettingsLayout.descriptionGap }) {
        Text($$.title).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor($$.selected ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurface)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis });
        if ($$.subtitle !== '' && $$.subtitle !== undefined && $$.subtitle !== null) {
          Text($$.subtitle).fontSize(11)
            .fontColor($$.selected ? colors(this.isDark).onPrimaryContainer : colors(this.isDark).onSurfaceVariant);
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start);
      if ($$.selected) {
        Image($r('app.media.ic_check')).width(18).height(18)
          .fillColor(colors(this.isDark).primary);
      }
    }
    .width('100%').padding({ top: 10, bottom: 10, left: 8, right: 8 })
    .borderRadius(SleepyShapes.small)
    .backgroundColor($$.selected ? colors(this.isDark).primaryContainer : colors(this.isDark).surfaceContainer)
    .onClick($$.onClick);
  }

  @Builder ExportItem(icon: string, title: ResourceStr, subtitle: ResourceStr,
    showTopSeparator: boolean, onClick: () => void) {
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      // kt:590-601 — Glasmio 分支 SettingsPreferenceEntry(裸 Icon 23 accent, 无 44 底板/无 600 字重/无 v14)
      SettingsPreferenceEntry({
        title: title,
        description: subtitle,
        leading: (): void => { this.ExportGlassLeading(icon); },
        hasLeading: true,
        onActivated: onClick,
        hasOnClick: true,
        showTopSeparator: showTopSeparator
      });
    } else {
      SettingsListRow({
        title: title,
        subtitle: subtitle,
        // kt:625 标题 = SettingsLayout.headingStyle = titleSmall 14 + SemiBold(600)
        titleFontWeight: SettingsLayout.headingStyle.fontWeight,
        showTopSeparator: showTopSeparator,
        onActivated: onClick,
        hasOnClick: true,
        leading: (): void => { this.ExportLeading(icon); },
        hasLeading: true,
        showDisclosure: 0,
        verticalPadding: 14
      });
    }
  }

  /** kt:595 Glasmio leading = Icon(icon, tint = LocalGlassColors.accent, size 23.dp); accent = primary (GlasmioChromeBridge:110) */
  @Builder ExportGlassLeading(icon: string) {
    if (icon === 'code') {
      Image($r('app.media.ic_code')).width(23).height(23).fillColor(colors(this.isDark).primary);
    } else if (icon === 'share') {
      Image($r('app.media.ic_share')).width(23).height(23).fillColor(colors(this.isDark).primary);
    } else if (icon === 'link') {
      Image($r('app.media.ic_link')).width(23).height(23).fillColor(colors(this.isDark).primary);
    } else if (icon === 'star') {
      Image($r('app.media.ic_star')).width(23).height(23).fillColor(colors(this.isDark).primary);
    } else if (icon === 'smart_toy') {
      Image($r('app.media.ic_smart_toy')).width(23).height(23).fillColor(colors(this.isDark).primary);
    } else {
      Image($r('app.media.ic_calendar_month')).width(23).height(23).fillColor(colors(this.isDark).primary);
    }
  }

  @Builder ExportLeading(icon: string) {
    // kt:610-621 Box 44×44 medium12 primaryContainer, Icon 默认 24 tint onPrimaryContainer
    Row() {
      if (icon === 'code') {
        Image($r('app.media.ic_code')).width(24).height(24).fillColor(colors(this.isDark).onPrimaryContainer);
      } else if (icon === 'share') {
        Image($r('app.media.ic_share')).width(24).height(24).fillColor(colors(this.isDark).onPrimaryContainer);
      } else if (icon === 'link') {
        Image($r('app.media.ic_link')).width(24).height(24).fillColor(colors(this.isDark).onPrimaryContainer);
      } else if (icon === 'star') {
        Image($r('app.media.ic_star')).width(24).height(24).fillColor(colors(this.isDark).onPrimaryContainer);
      } else if (icon === 'smart_toy') {
        Image($r('app.media.ic_smart_toy')).width(24).height(24).fillColor(colors(this.isDark).onPrimaryContainer);
      } else {
        Image($r('app.media.ic_calendar_month')).width(24).height(24).fillColor(colors(this.isDark).onPrimaryContainer);
      }
    }
    .width(44).height(44).borderRadius(SleepyShapes.medium)
    .backgroundColor(colors(this.isDark).primaryContainer)
    .justifyContent(FlexAlign.Center);
  }
}

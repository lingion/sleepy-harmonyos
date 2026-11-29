/**
 * 教务直连导入主屏 — 重写自 JwImportActivity.kt (315L)
 *
 * 流程：学校选择 → WebView 登录抓 HTML → 解析 → 配置确认 → 落库
 *
 * JwImportActivity → 一个 @Entry 页面（无 Android Activity 生命周期）
 * 所有函数/逻辑完整保留：
 *   - Stage 密封类（enum）
 *   - 学校选择 → WebView 登录 → 配置确认 → 导入落库 全流程
 *   - 错误/状态提示
 *   - 配置验证（日期格式、节次时间）
 *
 * 数据来源：schools.json 从 rawfile 加载，由 JwImportViewModel 解析
 */

import { JwSchoolInfo, isSchoolUnverified, schoolCanImport } from '../../jw/JwSchoolInfo';
import { JwCourse } from '../../jw/JwCourse';
import { JwImportViewModel } from '../../jw/JwImportViewModel';
import { PeriodInfo } from './JwWebViewLoginScreen';
import { SchoolSelectScreen } from './SchoolSelectScreen';
import { JwWebViewLoginScreen } from './JwWebViewLoginScreen';
import { TimeTableEntity, DEFAULT_TIME_JSON } from '../../model/ScheduleData';
import { SleepyDatabase } from '../../database/SleepyDatabase';
import { ScheduleRepository } from '../../model/ScheduleRepository';
import { promptAction } from '@kit.ArkUI';
import { router } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { SleepyThemeContext, WakeUpColorScheme, SleepyTypography, LightScheme } from '../../theme/Theme';
import { SCHOOL_CATALOG_JSON } from '../../jw/SchoolCatalog';

// Previewer 首次渲染时不使用组件实例 getter，直接使用模块级不可变配色。
// Builder 的 this 绑定在 Previewer 中不稳定，避免 this.colors 变成 undefined。
const IMPORT_PAGE_COLORS: WakeUpColorScheme = LightScheme;

// ─── Stage 枚举（对应 Kotlin sealed class Stage）───────
enum Stage {
  SelectSchool = 0,
  WebViewLogin = 1,
  ConfigureConfirm = 2
}

// ─── 导入用时间槽行结构 ───────────────────────────────
export class ImportTimeSlotRow { node: number = 0; start: string = ''; end: string = ''; }
interface ImportPeriodEntry {
  start: string;
  end: string;
}

// ─── 时间表工具函数 ──────────────────────────────────
function buildTimeJsonFromRows(rows: ImportTimeSlotRow[]): string {
  const output: ImportTimeSlotRow[] = [];
  for (const row of rows) { const item = new ImportTimeSlotRow(); item.node=row.node; item.start=row.start; item.end=row.end; output.push(item); }
  return JSON.stringify(output);
}

/**
 * 教务直连导入主屏
 * @Entry 页面，替代 Android JwImportActivity
 */
@Entry
@Component
struct JwImportPage {
  @State jwViewModel: JwImportViewModel = new JwImportViewModel();
  @State selectedSchool: JwSchoolInfo | null = null;
  @State stage: Stage = Stage.SelectSchool;
  @State errorMsg: string = "";
  @State statusMsg: string = "";
  @State importFinished: boolean = false;
  @State catalogNoticeSchool: JwSchoolInfo | null = null;

  // 数据库实例（由 initDatabaseAndSchools 初始化）
  private db: SleepyDatabase | null = null;
  private repo: ScheduleRepository | null = null;

  // 解析后的课程暂存 + 配置确认状态（完整保留 Kotlin 字段）
  @State parsedCourses: JwCourse[] = [];
  @State parsedSchool: JwSchoolInfo | null = null;
  @State configStartDate: string = "";
  private configTimeJson: string = "";
  @State configRows: ImportTimeSlotRow[] = [];
  @State confirmError: string = "";

  // 配置对话框控制器
  private dialogController: CustomDialogController | null = null;

  private get colors(): WakeUpColorScheme {
    // Keep this page deterministic in Previewer: the previewer may expose an
    // incomplete theme singleton during the first render.
    return LightScheme;
  }

  aboutToAppear(): void {
    this.initDatabaseAndSchools();
  }

  aboutToDisappear(): void {
    // 页面销毁时清理对话框控制器，防止内存泄漏
    if (this.dialogController) {
      this.dialogController.close();
      this.dialogController = null;
    }
  }

  // 初始化数据库 + 加载学校列表 JSON（从 rawfile 资源）
  private async initDatabaseAndSchools(): Promise<void> {
    try {
      this.db = await SleepyDatabase.init(getContext(this));
      let jsonText = SCHOOL_CATALOG_JSON;
      try {
        const rawfileData = getContext(this).resourceManager.getRawFileContentSync('schools.json');
        const decoded = new util.TextDecoder('utf-8').decode(rawfileData);
        if (decoded.trim().length > 0) {
          jsonText = decoded;
        } else {
          console.warn('[JwImport] schools.json rawfile returned empty; using embedded catalog');
        }
      } catch (resourceError) {
        console.warn(`[JwImport] rawfile unavailable; using embedded catalog: ${resourceError}`);
      }
      this.jwViewModel.loadSchoolsFromJson(jsonText);
      console.info(`[JwImport] schools loaded: ${this.jwViewModel.schools.length}`);
    } catch (e) {
      console.error(`[JwImport] initDatabaseAndSchools failed: ${e}`);
      this.errorMsg = '初始化失败，请检查 schools.json 资源文件';
    }
  }

  // ─── 学校选择回调（完整保留 Kotlin onSchoolSelected）───
  private onSchoolSelected = (school: JwSchoolInfo): void => {
    const protocolSupported = this.jwViewModel.supportsProtocol(school.type);
    if (!schoolCanImport(school, protocolSupported) || isSchoolUnverified(school)) {
      this.catalogNoticeSchool = school;
      return;
    }
    this.selectedSchool = school;
    this.stage = Stage.WebViewLogin;
    this.errorMsg = "";
  };

  private confirmCatalogNotice(): void {
    const school = this.catalogNoticeSchool;
    if (!school) {
      return;
    }
    this.catalogNoticeSchool = null;
    if (isSchoolUnverified(school) && schoolCanImport(school, this.jwViewModel.supportsProtocol(school.type))) {
      this.selectedSchool = school;
      this.stage = Stage.WebViewLogin;
      this.errorMsg = "";
    }
  }

  // ─── WebView HTML 抓取回调（完整保留 Kotlin onHtmlCaptured）───
  private onHtmlCaptured = (html: string, school: JwSchoolInfo, periods: PeriodInfo[]): void => {
    console.log(`[JwImport] onHtmlCaptured htmlLen=${html.length} type=${school.type} periods=${periods.length}`);
    this.statusMsg = "解析中…";
    this.errorMsg = "";

    try {
      const courses = this.jwViewModel.parseHtml(html, school.type || "");
      console.log(`[JwImport] parseHtml returned ${courses.length} courses`);

      if (courses.length === 0) {
        this.errorMsg = "解析结果为空，请确认已到达「个人课表」页（而非首页/登录页）";
        this.statusMsg = "";
        return;
      }

      // 不直接落库，进配置确认页（完整保留 Kotlin 逻辑）
      this.parsedCourses = courses;
      this.parsedSchool = school;

      // 根据课程实际节次数生成行；
      // 如果 WebView 抓到 periods 则预填，否则空行让用户填
      let maxNode = 1;
      for (const c of courses) {
        const maxVal = Math.max(c.startNode, c.endNode);
        if (maxVal > maxNode) maxNode = maxVal;
      }

      const periodMap = new Map<number, ImportPeriodEntry>();
      for (const p of periods) {
        const periodEntry: ImportPeriodEntry = { start: p.start, end: p.end };
        periodMap.set(p.node, periodEntry);
      }

      this.configRows = [];
      for (let node = 1; node <= maxNode; node++) {
        const filled = periodMap.get(node);
        this.configRows.push({
          node: node,
          start: filled ? filled.start : "",
          end: filled ? filled.end : ""
        });
      }
      this.configStartDate = "";
      this.configTimeJson = "";
      this.confirmError = "";
      this.stage = Stage.ConfigureConfirm;
      this.statusMsg = "";
      this.showConfigDialog();
    } catch (e) {
      console.error(`[JwImport] parseHtml failed: ${e}`);
      this.errorMsg = `解析失败: ${(e as Error).message}`;
      this.statusMsg = "";
    }
  };

  // 显示配置确认弹窗
  private showConfigDialog(): void {
    this.dialogController = new CustomDialogController({
      builder: this.ConfigDialogBuilder(),
      autoCancel: true,
      alignment: DialogAlignment.Center,
      customStyle: true
    });
    this.dialogController.open();
  }

  // ─── 配置确认对话框（完整保留 Kotlin ConfigureConfirm 阶段）───
  @Builder
  ConfigDialogBuilder() {
    Column() {
      // 标题区域
      Column() {
        Text("确认课表节次")
          .fontSize(SleepyTypography.titleLarge.fontSize)
          .fontWeight(FontWeight.Bold)
          .fontColor(IMPORT_PAGE_COLORS.onSurface)
        Text(`${this.parsedCourses.length} 门课程`)
          .fontSize(SleepyTypography.bodySmall.fontSize)
          .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
          .margin({ top: 4 })
      }
      .width('100%')
      .padding({ top: 20, bottom: 12, left: 20, right: 20 })
      .alignItems(HorizontalAlign.Start)

      // 滚动内容区
      Scroll() {
        Column() {
          // 学期起始日输入
          Column() {
            Text("第一周从哪天开始")
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
              .padding({ bottom: 4 })
            TextInput({ placeholder: "yyyy-MM-dd 如 2025-02-24", text: this.configStartDate })
              .width('100%')
              .height(40)
              .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
              .borderRadius(8)
              .padding({ left: 12 })
              .fontColor(IMPORT_PAGE_COLORS.onSurface)
              .onChange((value: string) => {
                this.configStartDate = value;
                this.confirmError = "";
              })
          }
          .width('100%')
          .margin({ bottom: 12 })

          // 节次时间编辑标题
          Text("节次时间表")
            .fontSize(SleepyTypography.titleSmall.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(IMPORT_PAGE_COLORS.onSurface)
            .width('100%')
            .margin({ bottom: 8 })

          // 节次时间行列表
          ForEach(this.configRows, (row: ImportTimeSlotRow, index: number) => {
            Row() {
              Text(`${row.node}`)
                .fontSize(SleepyTypography.bodySmall.fontSize)
                .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
                .width(24)

              TextInput({ placeholder: "HH:mm", text: row.start })
                .width(70)
                .height(36)
                .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
                .borderRadius(6)
                .fontSize(SleepyTypography.labelLarge.fontSize)
                .textAlign(TextAlign.Center)
                .fontColor(IMPORT_PAGE_COLORS.onSurface)
                .onChange((value: string) => {
                  const newRows: ImportTimeSlotRow[] = this.configRows.slice();
                  const oldRow: ImportTimeSlotRow = newRows[index];
                  newRows[index] = { node: oldRow.node, start: value, end: oldRow.end };
                  this.configRows = newRows;
                  this.confirmError = "";
                })

              Text("~")
                .fontSize(SleepyTypography.bodySmall.fontSize)
                .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
                .margin({ left: 6, right: 6 })

              TextInput({ placeholder: "HH:mm", text: row.end })
                .width(70)
                .height(36)
                .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
                .borderRadius(6)
                .fontSize(SleepyTypography.labelLarge.fontSize)
                .textAlign(TextAlign.Center)
                .fontColor(IMPORT_PAGE_COLORS.onSurface)
                .onChange((value: string) => {
                  const newRows: ImportTimeSlotRow[] = this.configRows.slice();
                  const oldRow: ImportTimeSlotRow = newRows[index];
                  newRows[index] = { node: oldRow.node, start: oldRow.start, end: value };
                  this.configRows = newRows;
                  this.confirmError = "";
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Start)
            .alignItems(VerticalAlign.Center)
            .margin({ bottom: 4 })
          }, (row: ImportTimeSlotRow) => `${row.node}`)

          // 错误提示
          if (this.confirmError) {
            Text(this.confirmError)
              .fontSize(SleepyTypography.bodySmall.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.error)
              .margin({ top: 8 })
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 360 })

      // 按钮区（完整保留 Kotlin confirmButton + dismissButton）
      Row() {
        Button("返回")
          .type(ButtonType.Normal)
          .backgroundColor(Color.Transparent)
          .fontColor(IMPORT_PAGE_COLORS.primary)
          .onClick(() => {
            if (this.dialogController) this.dialogController.close();
            this.stage = Stage.WebViewLogin;
            this.parsedCourses = [];
          })

        Button("确认导入")
          .type(ButtonType.Normal)
          .backgroundColor(IMPORT_PAGE_COLORS.primary)
          .fontColor(IMPORT_PAGE_COLORS.onPrimary)
          .borderRadius(20)
          .onClick(() => {
            this.confirmImport();
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .padding({ right: 20, bottom: 20, top: 12 })
    }
    .width('90%')
    .backgroundColor(IMPORT_PAGE_COLORS.surface)
    .borderRadius(16)
  }

  // ─── 确认导入（完整保留 Kotlin confirmButton onClick 验证逻辑）───
  private confirmImport(): void {
    // 验证起始日期格式
    if (!this.configStartDate || !/^\d{4}-\d{2}-\d{2}$/.test(this.configStartDate)) {
      this.confirmError = "日期格式应为YYYY-MM-DD";
      return;
    }

    // 验证节次时间完整性
    const emptyRows = this.configRows.filter(r => !r.start || !r.end);
    if (emptyRows.length > 0) {
      this.confirmError = `第 ${emptyRows[0].node} 节时间不能为空`;
      return;
    }

    // 验证时间格式 + 开始<结束
    const invalidRows = this.configRows.filter(r => {
      const startValid = /^\d{2}:\d{2}$/.test(r.start);
      const endValid = /^\d{2}:\d{2}$/.test(r.end);
      return !startValid || !endValid || r.start >= r.end;
    });
    if (invalidRows.length > 0) {
      this.confirmError = `第 ${invalidRows[0].node} 节时间无效（开始须早于结束）`;
      return;
    }

    this.confirmError = "";
    this.configTimeJson = buildTimeJsonFromRows(this.configRows);
    this.statusMsg = "解析中…";

    if (this.dialogController) this.dialogController.close();

    // 执行导入（完整保留 Kotlin importAsNewTable 逻辑）
    this.performImport();
  }

  // ─── 执行实际导入操作（完整保留 Kotlin scope.launch 导入逻辑）───
  private async performImport(): Promise<void> {
    try {
      let maxNode = 1;
      for (const r of this.configRows) {
        if (r.node > maxNode) maxNode = r.node;
      }

      const school = this.parsedSchool;
      if (!school) {
        this.errorMsg = "学校信息丢失";
        this.statusMsg = "";
        return;
      }

      if (!this.db) {
        this.errorMsg = "数据库未初始化，请返回重试";
        this.statusMsg = "";
        return;
      }

      // 使用已初始化的数据库实例创建 Repository
      this.repo = new ScheduleRepository(this.db);

      // 创建课表 → 插入课程（对应 Kotlin jwViewModel.importAsNewTable）
      const tableName = `教务导入 - ${this.selectedSchool?.name || ''}`;
      const tableId = await this.repo.insertTable(new TimeTableEntity({
        name: tableName,
        startDate: this.configStartDate,
        maxWeek: 20,
        nodesPerDay: maxNode,
        timeJson: this.configTimeJson || DEFAULT_TIME_JSON,
        isDefault: false
      }));

      const entities = this.jwViewModel.toCourseEntities(this.parsedCourses, tableId, '#FF6750A4');
      await this.repo.insertCourses(entities);

      console.log(`[JwImport] importAsNewTable tableId=${tableId} courses=${entities.length}`);
      this.statusMsg = `成功导入 ${entities.length} 门课程`;
      this.importFinished = true;

      // 延迟后自动返回（对应 Kotlin LaunchedEffect → finish()）
      setTimeout(() => {
        // SDK 验证: router.back() 返回上一页
        router.back();
      }, 1500);
    } catch (e) {
      console.error(`[JwImport] import failed: ${e}`);
      this.errorMsg = `导入失败: ${(e as Error).message}`;
      this.statusMsg = "";
    }
  }

  build() {
    Stack() {
      // ── 主内容区域 ──────────────────────────────
      if (this.importFinished) {
        // 导入完成状态（完整保留 Kotlin importFinished → finish() 流程）
        Column() {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(48)
            .fontColor(['#4CAF50'])
            .margin({ bottom: 12 })
          Text("导入完成")
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .fontWeight(FontWeight.Bold)
            .fontColor('#4CAF50')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(IMPORT_PAGE_COLORS.background)
      } else if (this.stage === Stage.SelectSchool) {
        // 学校选择阶段
        SchoolSelectScreen({
          viewModel: this.jwViewModel,
          onSchoolSelected: this.onSchoolSelected,
          onBack: () => {
            // 路由返回
            router.back();
          }
        })
      } else if (this.stage === Stage.WebViewLogin) {
        // WebView 登录阶段
        if (this.selectedSchool) {
          JwWebViewLoginScreen({
            school: this.selectedSchool,
            onHtmlCaptured: this.onHtmlCaptured,
            onBack: () => {
              this.stage = Stage.SelectSchool;
              this.errorMsg = "";
            }
          })
        } else {
          // 回退：无选中学校时返回选择页
          Column() {
            Text("加载中...")
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor(IMPORT_PAGE_COLORS.background)
          .onAppear(() => {
            this.stage = Stage.SelectSchool;
          })
        }
      }

      // ── 错误提示条（完整保留 Kotlin errorMsg Card）────
      if (this.errorMsg) {
        Column() {
          Row() {
            SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
              .fontSize(16)
              .fontColor([IMPORT_PAGE_COLORS.onErrorContainer])
              .margin({ right: 8 })
            Text(this.errorMsg)
              .fontSize(SleepyTypography.labelLarge.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onErrorContainer)
              .layoutWeight(1)
          }
          .width('100%')
          .padding(12)
          .backgroundColor(IMPORT_PAGE_COLORS.errorContainer)
          .borderRadius(8)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .position({ bottom: 80, left: 0 })
        .onClick(() => { this.errorMsg = ""; })
      }

      // ── 状态提示条（完整保留 Kotlin statusMsg Snackbar）───
      if (this.statusMsg) {
        Column() {
          Text(this.statusMsg)
            .fontSize(SleepyTypography.bodyMedium.fontSize)
            .fontColor(IMPORT_PAGE_COLORS.onSurface)
            .padding(12)
            .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
            .borderRadius(8)
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .position({ bottom: 16, left: 0 })
      }

      // ── 目录门控提示（对齐 Android catalogNotice AlertDialog）────
      if (this.catalogNoticeSchool) {
        Column() {
          Column() {
            Text(this.catalogNoticeSchool.name)
              .fontSize(SleepyTypography.titleMedium.fontSize)
              .fontWeight(FontWeight.Bold)
              .fontColor(IMPORT_PAGE_COLORS.onSurface)
            Text(this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
              && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))
              ? "此入口和协议尚未在该校验证。你可以先尝试登录，结果可能不完整或无法导入。"
              : "此学校尚无可尝试的已核实入口。可稍后再试或申请适配。")
              .fontSize(SleepyTypography.bodyMedium.fontSize)
              .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
              .margin({ top: 8 })
            Row() {
              Text("关闭")
                .fontSize(SleepyTypography.bodyMedium.fontSize)
                .fontColor(IMPORT_PAGE_COLORS.onSurfaceVariant)
                .onClick(() => { this.catalogNoticeSchool = null; })
              if (this.catalogNoticeSchool && isSchoolUnverified(this.catalogNoticeSchool)
                && schoolCanImport(this.catalogNoticeSchool, this.jwViewModel.supportsProtocol(this.catalogNoticeSchool.type))) {
                Text("仍要尝试")
                  .fontSize(SleepyTypography.bodyMedium.fontSize)
                  .fontColor(IMPORT_PAGE_COLORS.primary)
                  .fontWeight(FontWeight.Bold)
                  .margin({ left: 24 })
                  .onClick(() => this.confirmCatalogNotice())
              }
            }
            .margin({ top: 16 })
            .justifyContent(FlexAlign.End)
            .width('100%')
          }
          .padding(20)
          .borderRadius(16)
          .backgroundColor(IMPORT_PAGE_COLORS.surfaceContainerHigh)
          .width('86%')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor('#99000000')
        .onClick(() => { this.catalogNoticeSchool = null; })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(IMPORT_PAGE_COLORS.background)
  }
}
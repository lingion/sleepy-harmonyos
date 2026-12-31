/**
 * PeriodTableEditPage — 独立时间节次表编辑页
 * 对齐 Android ui/screen/mine/PeriodTableEditScreen.kt (506 行)
 *
 * 功能对齐:
 *   - 顶部栏: 返回 + 标题「作息表」(新建/编辑同款标题, 同 Android)
 *   - 名称输入框
 *   - 节次表编辑 (TimeSlotEditor: 手动/智慧节次)
 *   - 保存: 先校验 → 生成预览(受影响课表逐课旧时间→新时间) → 用户确认才落库
 *   - 删除按钮在页面底部 (v1.0.56 T7 之后删除在这里, 不是列表行)
 *   - 删除时把绑定作息冻结到课表内, 然后移除独立作息表
 *   - 复制: 弹命名框, 确认后才落库, 成功回管理页
 *
 * 路由参数: periodTableId (有则是编辑, 无则是新建)
 */
import { promptAction, router } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import { TimeSlotRow, SmartPeriodConfig, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { TimeTableEntity, CourseEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { validatePeriodRows } from '../utils/TimeTableUtils';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME, SleepyShapes, SleepyTypography } from '../theme/Theme';
import { TimeSlotEditor, resolveAutoPeriodConfig } from '../components/TimeSlotEditor';
import { CopyNameDialog } from '../components/CopyNameDialog';
import { DialogActionButtons } from '../components/DialogActionButtons';
import { PeriodTableShareSheet } from '../components/PeriodTableShareSheet';
import { PeriodTableExport } from '../parser/SleepyNativeExporter';
import { isTableNameTaken, suggestUniqueName } from './PeriodTablesPage';
import { SleepySubpageScaffold } from '../components/SleepySubpageScaffold';
import { withAlpha } from '../utils/HolidayGrey';
import { DOCK_THEME_CLASSIC, DOCK_THEME_LIQUID_GLASS, STORAGE_KEY_DOCK_THEME } from '../components/DockThemeSelector';
import { GlasmioIsolatedIconButton } from '../components/SettingsCards';
import { SettingsLayout } from '../components/SettingsLayout';
import {
  dialogShellWidth, dialogShellMaxWidth, dialogShellRadius, dialogShellScrim,
  dialogTitleFontSize, dialogTitleLineHeight, dialogTitleWeight, dialogTitleGap,
  dialogBodyFontSize, dialogBodyLineHeight, dialogContentPadding,
  dialogShellBackground, dialogShellBlur, dialogActionsInConfirmSlot,
  dialogBlurOptions
} from '../components/GlassDialogShell';

/**
 * prominent 容器 tint 档 — GlasmioChromeBridge.kt:433-441 tintColor≠Unspecified →
 * defaultGlassColors(isDark, tint) 覆盖 LocalGlassColors; GlassTokensKt.defaultGlassColors
 * 字节码 prominentContainer = accent.copy(alpha = isDark ? 0.76 : 0.84)。
 */
function glasmioProminentContainer(tintHex: string, isDark: boolean): string {
  return withAlpha(tintHex, isDark ? 0.76 : 0.84);
}

/**
 * prominent 内容色 — NavigationMaterialRendererKt.navigationGlassProminentContentColor
 * 字节码: sRGB 线性亮度 0.2126R + 0.7152G + 0.0722B, ×255 ≤ 195 → White else Black。
 * (对 prominentContainer 的 accent 取亮度, 玻璃实时折射为已知平台差异。)
 */
function glasmioProminentContent(tintHex: string): string {
  const raw: string = tintHex.replace('#', '');
  const body: string = raw.length === 8 ? raw.substring(2) : raw;
  const r: number = parseInt(body.substring(0, 2), 16) / 255;
  const g: number = parseInt(body.substring(2, 4), 16) / 255;
  const b: number = parseInt(body.substring(4, 6), 16) / 255;
  const lum: number = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return lum * 255 <= 195 ? '#FFFFFF' : '#000000';
}

/** 预览条目 — 一门课的旧时间 → 新时间 + 变化的节次编号 */
export class PeriodCourseChange {
  courseName: string = '';
  oldTime: string = '';
  newTime: string = '';
  changedNodes: number[] = [];
}

/** 预览结果 — 有变化的课 + 不变的课数 */
export class PeriodTablePreview {
  changedCourses: PeriodCourseChange[] = [];
  unchangedCount: number = 0;
}

/** 预览用节次 — Android TimeTableUtils.NodeTime 的钟点已规范化 HH:mm */
class PreviewNode {
  node: number = 0;
  start: string = '';
  end: string = '';
}

/**
 * Android TimeTableUtils.parseNodes (kt:82-98) 同口径严格解析 — 仅供保存预览:
 * 钟点 trim 后须匹配 (?:[01]\d|2[0-3]):[0-5]\d; 规范化 HH:mm; 按 node 升序;
 * node 重复或任一行非法 → 整表返空 (旧表无法解释 = 全部课程视为变化)。
 * 区别于共享宽松 parseTimeSlotRows (编辑器行播种用, 缺键补 smart 默认)。
 */
function parsePreviewNodes(timeJson: string): PreviewNode[] {
  try {
    const arr: object[] = JSON.parse(timeJson) as object[];
    const nodes: PreviewNode[] = [];
    for (let i = 0; i < arr.length; i++) {
      const rec = arr[i] as Record<string, Object>;
      const rawNode: Object | undefined = rec['node'];
      let nodeNum = i + 1;
      if (rawNode !== undefined) {
        // Android opt("node")?.toString()?.toIntOrNull() ?: error — 显式 null/非整数字符串 → 整表空
        if (rawNode === null) {
          return [];
        }
        const s = `${rawNode}`;
        if (!/^[+-]?\d+$/.test(s)) {
          return [];
        }
        nodeNum = Number.parseInt(s, 10);
        if (nodeNum < -2147483648 || nodeNum > 2147483647) {
          return [];
        }
      }
      const start = normalizePreviewClock(rec['start']);
      const end = normalizePreviewClock(rec['end']);
      if (start === null || end === null) {
        return [];
      }
      const n = new PreviewNode();
      n.node = nodeNum;
      n.start = start;
      n.end = end;
      nodes.push(n);
    }
    nodes.sort((a: PreviewNode, b: PreviewNode): number => a.node - b.node);
    for (let i = 1; i < nodes.length; i++) {
      if (nodes[i].node === nodes[i - 1].node) {
        return [];
      }
    }
    return nodes;
  } catch (e) {
    return [];
  }
}

/** Android parsePeriodClock + formatTime: 严格分钟钟点 → 两位补零 HH:mm; 非法返 null */
function normalizePreviewClock(raw: Object | undefined): string | null {
  if (typeof raw !== 'string') {
    return null;
  }
  const v = raw.trim();
  if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(v)) {
    return null;
  }
  const hour = Number.parseInt(v.substring(0, 2), 10);
  const minute = Number.parseInt(v.substring(3, 5), 10);
  return `${hour < 10 ? '0' : ''}${hour}:${minute < 10 ? '0' : ''}${minute}`;
}

/** Android nodeTime: 缺该节次 = null (无法解释) */
function previewNodeTime(nodes: PreviewNode[], n: number): string | null {
  const row = nodes.find((r: PreviewNode): boolean => r.node === n);
  return row === undefined ? null : `${row.start}-${row.end}`;
}

/**
 * 用 oldTimeJson / newTimeJson 各自解释节次编号, 产出逐课时间变化。
 * 逐节次对比 (任一节变了即算变) — 等同 Android TimeTableUtils.previewPeriodTableChange。
 * 纯函数 — 不触库不写库。
 */
export function previewPeriodTableChange(
  oldTimeJson: string,
  newTimeJson: string,
  courses: CourseEntity[]
): PeriodTablePreview {
  const preview = new PeriodTablePreview();
  const oldRows = parsePreviewNodes(oldTimeJson);
  const newRows = parsePreviewNodes(newTimeJson);

  for (const course of courses) {
    // 自定义时间的课起止照旧, 不参与解释
    if (course.ownTime || course.isIrregularTime) {
      continue;
    }
    const endNode = course.startNode + course.step - 1;
    const changedNodes: number[] = [];
    for (let n = course.startNode; n <= endNode; n++) {
      // Android kt:1135-1141: 两侧皆 null (都缺该节) 不算变化
      if (previewNodeTime(oldRows, n) !== previewNodeTime(newRows, n)) {
        changedNodes.push(n);
      }
    }
    if (changedNodes.length === 0) {
      preview.unchangedCount++;
      continue;
    }
    const change = new PeriodCourseChange();
    change.courseName = course.courseName;
    change.changedNodes = changedNodes;
    // Android courseTimeParts (kt:134-144): 首/末节缺任一 → null, UI 兜底 "?"
    const oldFirst = oldRows.find((r: PreviewNode): boolean => r.node === course.startNode);
    const oldLast = oldRows.find((r: PreviewNode): boolean => r.node === endNode);
    const newFirst = newRows.find((r: PreviewNode): boolean => r.node === course.startNode);
    const newLast = newRows.find((r: PreviewNode): boolean => r.node === endNode);
    change.oldTime = (oldFirst !== undefined && oldLast !== undefined)
      ? `${oldFirst.start}-${oldLast.end}` : '';
    change.newTime = (newFirst !== undefined && newLast !== undefined)
      ? `${newFirst.start}-${newLast.end}` : '';
    preview.changedCourses.push(change);
  }
  return preview;
}

/** 节次编号区间的展示文案 — 单节 course_node_format "第3节";
 *  多节 Android kt:381-385 是裸插值 "${first}-${last}" (非资源), 同口径 */
function nodesTag(changedNodes: number[], ctx: Context): string {
  if (changedNodes.length === 0) {
    return '';
  }
  if (changedNodes.length === 1) {
    return ctx.resourceManager.getStringByNameSync('course_node_format', `${changedNodes[0]}`);
  }
  return `${changedNodes[0]}-${changedNodes[changedNodes.length - 1]}`;
}

@Entry
@Component
struct PeriodTableEditPage {
  /** Android LocalSettingsRowsAlreadyInset 根默认 false (SettingsLayout.kt:59),
   * SettingsGroupedContent @Provide true — SettingsListRow(Glasmio)/SettingsPreferenceEntry 消费 */
  @Provide({allowOverride: 'settingsRowsAlreadyInset'}) rowsAlreadyInset: boolean = false;
  @State name: string = '';
  @State slotRows: TimeSlotRow[] = [];
  @State smartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  @State timeSlotsExpanded: boolean = true;
  @State error: string = '';
  @State saving: boolean = false;
  /** 预览态 — 非 null 时显示确认弹窗, 确认才落库 */
  @State pendingPreview: PeriodTablePreview | null = null;
  /** 预览确认时落库的快照 — Android pendingSave: 弹窗期间字段改动不得渗入已确认内容 */
  @State pendingSave: PeriodTableEntity | null = null;
  @State pendingBoundCount: number = 0;
  @State showDeleteConfirm: boolean = false;
  @State showCopyDialog: boolean = false;
  @State copyName: string = '';
  /** 分享格式选择弹窗 — 对齐 Android PeriodTableEditScreen 的 showShareSheet */
  @State showShareSheet: boolean = false;
  @State scrollY: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  @StorageProp(STORAGE_KEY_DOCK_THEME) dockTheme: string = DOCK_THEME_CLASSIC;

  private periodTableId: number = 0;
  /** 已开始退场 (删行是异步的), 期间吞掉再次返回 */
  private leaving: boolean = false;
  @State private isNew: boolean = true;
  /** issue#40: 新建行是否仍未保存 — 确认保存后翻 false, 返回不再清行 (Android unsavedNew) */
  @State private unsavedNew: boolean = false;
  /** 名称字段聚焦 — Material 浮动标签 + fieldColors focusedLabelColor=primary */
  @State private nameFocused: boolean = false;
  private repo: ScheduleRepository | null = null;
  @State periodTable: PeriodTableEntity | null = null;
  @State allPeriodTables: PeriodTableEntity[] = [];
  @State allTables: TimeTableEntity[] = [];
  private scroller: Scroller = new Scroller();

  async aboutToAppear(): Promise<void> {
    try {
      const params = router.getParams() as Record<string, Object>;
      this.periodTableId = (params?.['periodTableId'] as number) ?? 0;
      this.isNew = this.periodTableId <= 0;

      await AppPrefs.init(getContext(this));
      const themeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, themeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);

      if (this.periodTableId > 0) {
        this.periodTable = await this.repo.getPeriodTable(this.periodTableId);
        if (this.periodTable) {
          this.name = this.periodTable.name;
          this.slotRows = TimeTableUtils.parseTimeSlotRows(this.periodTable.timeJson);
          this.smartConfig = this.decodeSmartConfig(this.periodTable.smartConfigJson, this.slotRows);
        } else {
          this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_not_found'));
        }
      } else {
        // 新建模式 — Android 创建即落库 (ScheduleViewModel.kt:172-184 newPeriodEditorCreation:
        // insertPeriodTable(name = period_table_new), 默认 12 节), 返回未保存则整行丢弃,
        // 管理页不留空壳; 标题走 period_tables_title, 删除键隐藏 (unsavedNew)。
        if (!this.repo) {
          throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
        }
        const created = new PeriodTableEntity({
          name: getContext(this).resourceManager.getStringSync($r('app.string.period_table_new')),
          nodesPerDay: 12,
          timeJson: DEFAULT_TIME_JSON,
          smartConfigJson: '',
          createdAt: 0,
          updatedAt: 0
        });
        const newId = await this.repo.insertPeriodTable(created);
        this.periodTableId = newId;
        this.periodTable = await this.repo.getPeriodTable(newId);
        this.unsavedNew = true;
        if (this.periodTable) {
          this.name = this.periodTable.name;
          this.slotRows = TimeTableUtils.parseTimeSlotRows(this.periodTable.timeJson);
          this.smartConfig = this.decodeSmartConfig(this.periodTable.smartConfigJson, this.slotRows);
        }
      }

      await this.loadNames();
    } catch (e) {
      console.error('PeriodTableEditPage: error', e);
      this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_op_failed'));
    }
  }

  /** 拉取全库课表名 / 作息表名 — 撞名检查用 */
  async loadNames(): Promise<void> {
    try {
      if (!this.repo) {
        return;
      }
      this.allPeriodTables = await this.repo.getAllPeriodTables();
      this.allTables = await this.repo.getAllTables();
    } catch (e) {
      console.error('PeriodTableEditPage: loadNames failed', e);
    }
  }

  /**
   * smartConfigJson → config (空串/损坏 = null)。
   * 已存配置仍能 derive 出当前行 → 原样保留; 否则按当前行重推断;
   * 行不可推断 → 最简默认兜底 (同 Android issue#23 Task 4 口径)。
   */
  private decodeSmartConfig(json: string, rows: TimeSlotRow[]): SmartPeriodConfig {
    const stored = SmartPeriodConfig.fromJson(json);
    const resolved = this.resolveAutoConfig(rows, stored);
    if (resolved !== null) {
      return resolved;
    }
    const fallback = new SmartPeriodConfig();
    fallback.totalPeriods = Math.max(rows.length, 1);
    const first = rows.length > 0 ? rows[0] : null;
    fallback.startTime = first !== null && first.start.trim() !== '' ? first.start : '08:00';
    return fallback;
  }

  /**
   * 手动改行后 smartConfig 同步重播种 — 共享真源实现
   * (components/TimeSlotEditor.resolveAutoPeriodConfig = Android TimeSlotEditor.kt:93-112,
   *  内部走 TimeTableUtils.inferSmartPeriodConfig 完整推断: 混合时长组/标签承接/断号判定)。
   */
  private resolveAutoConfig(rows: TimeSlotRow[], stored: SmartPeriodConfig | null): SmartPeriodConfig | null {
    return resolveAutoPeriodConfig(rows, stored);
  }

  /**
   * Android TimeSlotEditor.kt:146-150 encodeMatchingSmartPeriodConfig =
   * resolveAutoPeriodConfig(rows, stored)?.takeIf { validationError() == null }?.let { Json.encodeToString(it) }.orEmpty()
   * — 归一后配置合法即原样序列化, 不做逐行比对 (stored 能 derive 出当前行时 resolve 已定点保留)。
   */
  private encodeMatchingSmartPeriodConfig(rows: TimeSlotRow[], stored: SmartPeriodConfig): string {
    const resolved = this.resolveAutoConfig(rows, stored);
    if (resolved === null) {
      return '';
    }
    if (resolved.validationError() !== null) {
      return '';
    }
    return resolved.toJson();
  }

  /** 复制名是否已被占用 (复制场景不排除任何表 — 源表仍在, 建议名永远 ≠ 源名) */
  private copyNameTaken(): boolean {
    const candidate = this.copyName.trim();
    if (candidate === '') {
      return false;
    }
    const tableNames = this.allTables.map((t: TimeTableEntity): string => t.name);
    const periodNames = this.allPeriodTables.map((p: PeriodTableEntity): string => p.name);
    return isTableNameTaken(candidate, tableNames, periodNames);
  }

  /** 节次行变化 — 同步重播种 smartConfig; Android kt:263-268: 重播种失败保持旧值 (resolve ?: smartConfig.value) */
  private onRowsChange(newRows: TimeSlotRow[]): void {
    this.slotRows = newRows;
    const resolved = this.resolveAutoConfig(newRows, this.smartConfig);
    this.smartConfig = resolved !== null ? resolved : this.smartConfig;
  }

  private onSmartConfigChange(config: SmartPeriodConfig): void {
    this.smartConfig = config;
  }

  /** 绑定本表的课表数 */
  private boundCount(): number {
    if (this.periodTable === null) {
      return 0;
    }
    let count = 0;
    for (const t of this.allTables) {
      if (t.periodTableId === this.periodTable?.id) {
        count++;
      }
    }
    return count;
  }

  /**
   * 保存 — 先校验 → 生成预览 → 用户确认才落库。
   * 取消预览 = 零写库 (§5.2 用户取消权)。
   */
  private async prepareSave(): Promise<void> {
    if (this.saving) return;
    this.saving = true;
    try {
      // 行未载入时 id 为 0, 更新语句命中零行却不报错, 不能当成保存成功
      if (!this.repo || this.periodTable === null) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
      }
      const validation = validatePeriodRows(this.slotRows);
      if (validation.kind !== 'valid') {
        this.error = validation.errorMessage(getContext(this));
        return;
      }
      this.error = '';

      const newTimeJson = TimeTableUtils.buildTimeJsonFromRows(this.slotRows);
      const oldTimeJson = this.periodTable !== null ? this.periodTable.timeJson : newTimeJson;

      // 预览: 全库范围内所有绑定本表的课程。
      // state.courses 只装当前选中表的课, 必须从 repo 拉全库课程再按绑定表过滤。
      const boundIds: number[] = [];
      for (const t of this.allTables) {
        if (this.periodTable !== null && t.periodTableId === this.periodTable.id) {
          boundIds.push(t.id);
        }
      }
      const allCourses: CourseEntity[] = [];
      for (const id of boundIds) {
        const courses = await this.repo.getCourses(id);
        for (const c of courses) {
          allCourses.push(c);
        }
      }
      // Android kt:296-311: 确认时落库的是这一刻的快照 (pendingSave), 弹窗期间的字段改动不渗入
      const smartConfigJson = this.encodeMatchingSmartPeriodConfig(this.slotRows, this.smartConfig);
      const finalName = this.name.trim() === ''
        ? (this.periodTable !== null ? this.periodTable.name : getContext(this).resourceManager.getStringSync($r('app.string.pg_new_period_table_name')))
        : this.name.trim();
      this.pendingSave = new PeriodTableEntity({
        id: this.periodTable !== null ? this.periodTable.id : 0,
        name: finalName,
        nodesPerDay: Math.max(this.slotRows.length, 1),
        timeJson: newTimeJson,
        smartConfigJson: smartConfigJson,
        comboScheduleJson: this.periodTable !== null ? this.periodTable.comboScheduleJson : '',
        createdAt: this.periodTable !== null ? this.periodTable.createdAt : 0,
        updatedAt: this.periodTable !== null ? this.periodTable.updatedAt : 0
      });
      this.pendingPreview = previewPeriodTableChange(oldTimeJson, newTimeJson, allCourses);
      this.pendingBoundCount = this.boundCount();
    } catch (e) {
      console.error('PeriodTableEditPage: prepareSave failed', e);
      this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_save_failed'));
    } finally {
      this.saving = false;
    }
  }

  /** Android handlePeriodBack (kt:158-168): 保存中吞掉返回; 新建未保存行返回即丢弃 */
  private requestBack(): void {
    if (this.saving) return;
    if (this.unsavedNew) {
      this.finishAndBack();
      return;
    }
    this.handleBack();
  }

  private handleBack(): void {
    if (this.saving) return;
    router.back();
  }

  /** 统一退场 — 未保存的新建行先删 (onlyIfUnbound), 已保存/编辑态直接返回 */
  private finishAndBack(): void {
    if (this.leaving) return;
    this.leaving = true;
    if (this.unsavedNew && this.repo !== null && this.periodTableId > 0) {
      this.unsavedNew = false;
      const repo = this.repo;
      const id = this.periodTableId;
      // Android discardNewPeriodTable = repo.deletePeriodTable(id, onlyIfUnbound=true)
      // (PeriodTableDeletion.kt:23-24: 已被课表绑定的行不得丢弃)。
      // 鸿蒙 repo.deletePeriodTable 无 onlyIfUnbound 形参 (共享仓储不在本代理独占面),
      // 页内以 boundTableCount 前置守卫等价实现。
      repo.boundTableCount(id).then((bound: number): Promise<boolean> => {
        if (bound > 0) {
          return Promise.resolve(false);
        }
        return repo.deletePeriodTable(id);
      }).then((): void => {
        router.back();
      }).catch((e: Object): void => {
        console.error('PeriodTableEditPage: discard failed', e);
        router.back();
      });
      return;
    }
    router.back();
  }

  onBackPress(): boolean {
    // 丢弃新建行期间已经在退场, 再放行系统返回会多退一页
    if (this.leaving) return true;
    if (this.saving) return true;
    if (this.showShareSheet) { this.showShareSheet = false; return true; }
    if (this.showCopyDialog) { this.showCopyDialog = false; return true; }
    if (this.showDeleteConfirm) { this.showDeleteConfirm = false; return true; }
    if (this.pendingPreview !== null) {
      this.pendingPreview = null;
      this.pendingSave = null;
      return true;
    }
    // 新建未保存 — 接管系统返回, 走丢弃路径 (Android PeriodEdit BackHandler(unsavedNew))
    if (this.unsavedNew) {
      this.finishAndBack();
      return true;
    }
    return false;
  }

  /** 确认保存 — 真正落库 */
  private async confirmSave(): Promise<void> {
    try {
      if (this.saving) {
        return;
      }
      if (!this.repo) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_data_not_loaded')));
      }
      this.saving = true;
      const toSave: PeriodTableEntity | null = this.pendingSave;
      this.pendingPreview = null;
      this.pendingSave = null;
      if (toSave === null) {
        this.saving = false;
        return;
      }
      // 编辑/新建统一走 updatePeriodTable (= Android repo.savePeriodTable,
      // 课程行零改动 + 边缘节次原子迁移, ScheduleRepository.kt:634-663)
      await this.repo.updatePeriodTable(toSave);
      // issue#40: 已确认保存 — 新建行的丢弃标记解除, 返回不再清行
      this.unsavedNew = false;
      this.saving = false;
      this.finishAndBack();
    } catch (e) {
      console.error('PeriodTableEditPage: confirmSave failed', e);
      this.saving = false;
      this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_save_failed'));
    }
  }

  /** 删除确认 — 绑定课表的作息在仓库事务内保留 */
  private async deletePeriodTable(): Promise<void> {
    if (this.saving) return;
    this.saving = true;
    try {
      if (!this.repo || this.periodTable === null) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_not_deletable')));
      }
      const deleted = await this.repo.deletePeriodTable(this.periodTable.id);
      this.showDeleteConfirm = false;
      this.saving = false;
      if (!deleted) {
        this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_delete_failed'));
        return;
      }
      this.unsavedNew = false;
      this.finishAndBack();
    } catch (e) {
      console.error('PeriodTableEditPage: deletePeriodTable failed', e);
      this.saving = false;
      this.showDeleteConfirm = false;
      this.error = getContext(this).resourceManager.getStringSync($r('app.string.pg_delete_failed'));
    }
  }

  /** 复制 — 先命名, 确认后才落库; 成功后回管理页 */
  private async confirmCopy(): Promise<void> {
    if (this.saving) return;
    try {
      if (!this.repo || this.periodTable === null) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_not_copyable')));
      }
      const candidate = this.copyName.trim();
      // 撞名拦截 — Android copyPeriodTableAs 撞名返回 -2 (不落库, 静默留在弹窗, kt:496-504)
      if (this.copyNameTaken()) {
        return;
      }
      this.saving = true;
      const newId = await this.repo.copyPeriodTableAs(this.periodTable.id, candidate);
      this.saving = false;
      if (newId <= 0) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_period_copy_failed')) });
        return;
      }
      if (newId > 0) {
        this.showCopyDialog = false;
        // Android onCopied: 新建未保存源表先丢弃再回管理页, 不留空壳 (SleepyNavHost.kt:548-551)
        this.finishAndBack();
      }
    } catch (e) {
      console.error('PeriodTableEditPage: confirmCopy failed', e);
      this.saving = false;
      // 命名框仍盖着页面, 页内错误文字看不见, 改用浮层提示
      promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_period_copy_failed')) });
    }
  }

  build() {
    Stack() {
      Column() {
        SleepySubpageScaffold({
          title: this.isNew ? $r('app.string.period_tables_title') : $r('app.string.period_table_edit_title'),
          onBack: (): void => { this.requestBack(); },
          contentOffsetY: this.scrollY,
          content: (): void => { this.PageBody(); },
          actions: (): void => { this.TopBarActions(); }
        })
      }
      .width('100%')
      .height('100%');

      // ── 保存前预览确认弹窗 (§9 决策 3) ──
      if (this.pendingPreview !== null) {
        this.SavePreviewDialog();
      }

      // ── 删除确认弹窗 ──
      if (this.showDeleteConfirm) {
        this.DeleteConfirmDialog();
      }

      // ── 复制命名弹窗 ──
      if (this.showCopyDialog) {
        CopyNameDialog({
          title: getContext(this).resourceManager.getStringSync($r('app.string.period_table_copy_dialog_title')),
          name: this.copyName,
          nameLabel: getContext(this).resourceManager.getStringSync($r('app.string.period_table_name_label')),
          nameTaken: this.copyNameTaken(),
          isDark: this.isDark,
          onNameChange: (value: string) => { this.copyName = value; },
          onConfirm: () => { this.confirmCopy(); },
          onDismiss: () => { this.showCopyDialog = false; }
        });
      }

      // ── 分享格式选择弹窗 (原生格式 / JSON 二选一) ──
      // 条件挂载: Sheet 根节点的全屏宽高与 32% 遮罩不随 visible 变化, 常挂会压暗并拦截整页触摸
      // (AGC 审核 1.1.0「新增作息表: 界面无法操作」); 同 SchedulePage ShareScheduleSheet 的挂载方式。
      if (this.showShareSheet) {
        PeriodTableShareSheet({
          periodTable: this.shareExportModel(),
          visible: this.showShareSheet,
          isDark: this.isDark,
          onDismiss: () => { this.showShareSheet = false; }
        });
      }
    }
  }

  // ── 顶栏动作按钮 — 分享 / 复制 (对齐 Android PeriodTableEditScreen 顶栏 actions) ──
  @Builder
  TopBarActions() {
    // glass 分支 (PeriodTableEditScreen.kt:179-196): GlasmioIsolatedIconButton
    // (GlasmioChromeBridge.kt:367-399, 44 盒 / 20 图标), tint=onBackground;
    // classic = IconButton 48 盒 Outlined 图标 padding12 (kt:194-201)
    if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
      GlasmioIsolatedIconButton({
        icon: $r('app.media.ic_share'),
        contentDesc: $r('app.string.period_table_share_sheet_title'),
        tint: colors(this.isDark).onBackground,
        onActivated: (): void => { this.showShareSheet = true; }
      });
      GlasmioIsolatedIconButton({
        icon: $r('app.media.ic_content_copy'),
        contentDesc: $r('app.string.period_table_copy'),
        tint: colors(this.isDark).onBackground,
        onActivated: (): void => { this.startCopy(); }
      });
    } else {
      // 分享作息表 (原生格式 / JSON 二选一) — 对齐 Android PeriodTableEditScreen
      // 顶栏 actions 里的 Share 图标 → showShareSheet
      Image($r('app.media.ic_share'))
        .width(48).height(48)
        .fillColor(colors(this.isDark).onBackground)
        .padding(12)
        .accessibilityText($r('app.string.period_table_share_sheet_title'))
        .onClick(() => { this.showShareSheet = true; });
      // 复制按钮 (v1.0.56 T8: 复制先弹命名框, 确认后才落库)
      Image($r('app.media.ic_content_copy'))
        .width(48).height(48)
        .fillColor(colors(this.isDark).onBackground)
        .padding(12)
        .accessibilityText($r('app.string.period_table_copy'))
        .onClick(() => { this.startCopy(); });
    }
  }

  @Builder
  PageBody() {
    Scroll(this.scroller) {
          Column({ space: 12 }) {
            // ── 名称输入框 (kt:222-231: TextField + fieldColors, 浮动标签在字段内;
            //    无 isError/撞名拦截 — 撞名红字只属于 CopyNameDialog) ──
            Column() {
              Column() {
                if (this.nameFocused || this.name !== '') {
                  Text($r('app.string.period_table_name_label'))
                    .fontSize(12)
                    .fontColor(this.nameFocused ? colors(this.isDark).primary : colors(this.isDark).onSurfaceVariant)
                    .width('100%');
                }
                TextInput({
                  text: this.name,
                  placeholder: (this.nameFocused || this.name !== '') ? '' : $r('app.string.period_table_name_label')
                })
                  .fontSize(SleepyTypography.bodyLarge.fontSize)
                  .fontColor(colors(this.isDark).onSurface)
                  .placeholderColor(colors(this.isDark).onSurfaceVariant)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0, top: (this.nameFocused || this.name !== '') ? 0 : 8, bottom: (this.nameFocused || this.name !== '') ? 0 : 8 })
                  .width('100%')
                  .onEditChanged((isEditing: boolean) => { this.nameFocused = isEditing; })
                  .onChange((value: string) => { this.name = value; });
              }
              .width('100%')
              .constraintSize({ minHeight: 56 })
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .borderRadius(SleepyShapes.medium)
              .backgroundColor(colors(this.isDark).surfaceContainerHighest);
            }
            .width('100%')
            .padding(16)
            // 名称卡 kt:219: clip(glass FlClashGlassShape(26f) / classic shapes.extraLarge)
            .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.extraLarge)
            .backgroundColor(colors(this.isDark).surfaceContainer);

            // ── 节次时间表 (可折叠) ──
            Column() {
              // AccordionHeader (AccordionControls.kt:180-206): h16 v8 min48, gap8,
              // 内容 weight(1f) + AccordionIconButton 48 盒内 ExpandMore 24 旋转 0↔180
              Row({ space: 8 }) {
                Column() {
                  Text($r('app.string.edit_table_time_slots'))
                    .fontSize(SettingsLayout.itemStyle.fontSize).fontWeight(SettingsLayout.itemStyle.fontWeight)
                    .fontColor(colors(this.isDark).onSurface);
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_slots_toggle').id, this.slotRows.length,
                    this.timeSlotsExpanded
                      ? getContext(this).resourceManager.getStringSync($r('app.string.collapse'))
                      : getContext(this).resourceManager.getStringSync($r('app.string.expand'))))
                    .fontSize(12)
                    .fontColor(colors(this.isDark).onSurfaceVariant);
                }.alignItems(HorizontalAlign.Start).layoutWeight(1);

                Stack() {
                  Image($r('app.media.ic_expand_more'))
                    .width(24).height(24)
                    .fillColor(colors(this.isDark).onSurfaceVariant)
                    .rotate({ angle: this.timeSlotsExpanded ? 180 : 0 });
                }
                .width(48).height(48)
              }
              .width('100%')
              .constraintSize({ minHeight: 48 })
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => { this.timeSlotsExpanded = !this.timeSlotsExpanded; });

              if (this.timeSlotsExpanded) {
                Column() {
                  TimeSlotEditor({
                    rows: $slotRows,
                    smartConfig: this.smartConfig,
                    isDark: this.isDark,
                    onRowsChange: (rows: TimeSlotRow[]) => { this.onRowsChange(rows); },
                    onSmartConfigChange: (config: SmartPeriodConfig) => { this.onSmartConfigChange(config); }
                  });
                }
                .padding({ left: 16, right: 16, bottom: 16 });
              }
            }
            .width('100%')
            // 节次卡 kt:241: clip(glass FlClashGlassShape(26f) / classic shapes.extraLarge)
            .borderRadius(this.dockTheme === DOCK_THEME_LIQUID_GLASS ? 26 : SleepyShapes.extraLarge)
            .backgroundColor(colors(this.isDark).surfaceContainer);

            if (this.error) {
              Text(this.error)
                .fontSize(14)
                .fontColor(colors(this.isDark).error)
                .width('100%')
                .padding({ left: 4, right: 4 });
            }

            // ── 保存按钮 (kt:284-317 SleepyGlassActionButton → Material Button 默认
            //    MinHeight 40 + ContentPadding h24 v8; Icon 24 + gap8 + labelLarge 14 Medium;
            //    enabled = !saving → M3 disabled: 容器 onSurface@0.12, 内容 onSurface@0.38) ──
            // glass 分支 (kt:298-337 SleepyGlassActionButton → GlasmioProminentActionButton Large=50,
            // GlasmioChromeBridge.kt:458-499 + GlasmioButtonDefaults.LargeHeight=50 字节码):
            // Capsule + hPad20 + Row spacedBy4 + Icon20(Rounded.Check kt:334) + 14/20 W510;
            // saving 禁用 → GlassButtonsKt.disabledButtonColors 字节码 容器 onSurface@0.12/内容@0.38
            if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
              Button() {
                Row({ space: 4 }) {
                  Image($r('app.media.ic_check_rounded'))
                    .fillColor(this.saving
                      ? withAlpha(colors(this.isDark).onSurface, 0.38)
                      : glasmioProminentContent(colors(this.isDark).primary))
                    .width(20).height(20);
                  Text($r('app.string.edit_table_save'))
                    .fontSize(14)
                    .lineHeight(20)
                    .fontWeight(510)
                    .fontColor(this.saving
                      ? withAlpha(colors(this.isDark).onSurface, 0.38)
                      : glasmioProminentContent(colors(this.isDark).primary));
                }
                .alignItems(VerticalAlign.Center)
              }
              .type(ButtonType.Capsule)
              .width('100%')
              .constraintSize({ minHeight: 50 })
              .padding({ left: 20, right: 20 })
              .backgroundColor(this.saving
                ? withAlpha(colors(this.isDark).onSurface, 0.12)
                : glasmioProminentContainer(colors(this.isDark).primary, this.isDark))
              .enabled(!this.saving)
              .onClick(() => { this.prepareSave(); });
            } else {
              Row({ space: 8 }) {
                Image($r('app.media.ic_check'))
                  .width(24).height(24)
                  .fillColor(this.saving
                      ? withAlpha(colors(this.isDark).onSurface, 0.38)
                      : colors(this.isDark).onPrimary);
                Text($r('app.string.edit_table_save'))
                  .fontSize(SleepyTypography.labelLarge.fontSize)
                  .lineHeight(SleepyTypography.labelLarge.lineHeight)
                  .fontColor(this.saving
                    ? withAlpha(colors(this.isDark).onSurface, 0.38)
                    : colors(this.isDark).onPrimary)
                  .fontWeight(FontWeight.Medium);
              }
              .width('100%').constraintSize({ minHeight: 40 })
              .padding({ left: 24, right: 24, top: 8, bottom: 8 })
              .justifyContent(FlexAlign.Center)
              .borderRadius(SleepyShapes.large)
              .backgroundColor(this.saving
                ? withAlpha(colors(this.isDark).onSurface, 0.12)
                : colors(this.isDark).primary)
              .enabled(!this.saving)
              .onClick(() => { this.prepareSave(); });
            }

            // ── 删除按钮 (v1.0.56 T7: 删除入口在编辑页底部; kt:321-341 仅 !unsavedNew 显示,
            //    errorContainer 色块 + onErrorContainer, Icon 24 + gap8 + labelLarge) ──
            if (!this.unsavedNew && !this.isNew) {
              // glass 分支 (kt:341-357): tintColor=colors.error → defaultGlassColors(isDark,error);
              // deleteTint=Unspecified(kt:354-355) → 图标/文字继承 prominent 内容色
              if (this.dockTheme === DOCK_THEME_LIQUID_GLASS) {
                Button() {
                  Row({ space: 4 }) {
                    Image($r('app.media.ic_delete_rounded'))
                      .fillColor(glasmioProminentContent(colors(this.isDark).error))
                      .width(20).height(20);
                    Text($r('app.string.period_table_delete_confirm'))
                      .fontSize(14)
                      .lineHeight(20)
                      .fontWeight(510)
                      .fontColor(glasmioProminentContent(colors(this.isDark).error));
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .type(ButtonType.Capsule)
                .width('100%')
                .constraintSize({ minHeight: 50 })
                .padding({ left: 20, right: 20 })
                .backgroundColor(glasmioProminentContainer(colors(this.isDark).error, this.isDark))
                .onClick(() => { this.showDeleteConfirm = true; });
              } else {
                Row({ space: 8 }) {
                  Image($r('app.media.ic_delete'))
                    .width(24).height(24).fillColor(colors(this.isDark).onErrorContainer);
                  Text($r('app.string.period_table_delete_confirm'))
                    .fontSize(SleepyTypography.labelLarge.fontSize)
                    .lineHeight(SleepyTypography.labelLarge.lineHeight)
                    .fontColor(colors(this.isDark).onErrorContainer).fontWeight(FontWeight.Medium);
                }
                .width('100%').constraintSize({ minHeight: 40 })
                .padding({ left: 24, right: 24, top: 8, bottom: 8 })
                .justifyContent(FlexAlign.Center)
                .borderRadius(SleepyShapes.large)
                .backgroundColor(colors(this.isDark).errorContainer)
                .onClick(() => { this.showDeleteConfirm = true; });
              }
            }

          }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 28 });
        }
    .align(Alignment.TopStart)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .onDidScroll((): void => {
      this.scrollY = this.scroller.currentOffset().yOffset;
    });
  }

  // ── 分享用的作息表导出模型 — Android kt:472-476 传已保存实体 periodTable (非草稿);
  //    PeriodTableShareSheet.kt:41 periodTable: PeriodTableEntity ──
  private shareExportModel(): PeriodTableExport | null {
    const pt: PeriodTableEntity | null = this.periodTable;
    if (pt === null) {
      return null;
    }
    return new PeriodTableExport(
      pt.id,
      pt.name,
      pt.nodesPerDay,
      pt.timeJson
    );
  }

  // ── 打开复制命名框 (先算顺延建议名) ──
  private startCopy(): void {
    if (this.periodTable === null) {
      return;
    }
    const tableNames = this.allTables.map((t: TimeTableEntity): string => t.name);
    const periodNames = this.allPeriodTables.map((p: PeriodTableEntity): string => p.name);
    this.copyName = suggestUniqueName(this.periodTable.name, tableNames, periodNames);
    this.showCopyDialog = true;
  }

  // ── 保存前预览弹窗 ──
  @Builder
  SavePreviewDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick(() => { this.pendingPreview = null; this.pendingSave = null; });

      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (PeriodTableEditScreen.kt:368-437): actions 在 confirm 槽 (kt:433),
        // text 尾 Spacer+actions 仅 classic (kt:426); 逐课行保留 caller bodySmall (kt:414-419)
        Column() {
          Column() {
            Text($r('app.string.period_table_save_preview_title'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: SettingsLayout.descriptionGap }) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_summary').id, this.pendingBoundCount,
                this.pendingPreview?.changedCourses.length ?? 0, this.pendingPreview?.unchangedCount ?? 0))
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');

              // 逐课旧时间→新时间 (§5.2) + 变化节次标注, 最多列 8 行防溢出 (kt:406-421 bodySmall)
              ForEach(this.pendingPreview?.changedCourses.slice(0, 8) ?? [],
                (change: PeriodCourseChange) => {
                  Text(`${change.courseName}(${nodesTag(change.changedNodes, getContext(this))}): ${change.oldTime.length > 0 ? change.oldTime : '?'} → ${change.newTime.length > 0 ? change.newTime : '?'}`)
                    .fontSize(12)
                    .fontColor(colors(this.isDark).onSurface)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%');
                }, (change: PeriodCourseChange, index: number) => `${index}-${change.courseName}-${nodesTag(change.changedNodes, getContext(this))}`);

              if ((this.pendingPreview?.changedCourses.length ?? 0) > 8) {
                Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_more').id, (this.pendingPreview?.changedCourses.length ?? 0) - 8))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%');
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_confirm')),
            onConfirm: (): void => { this.confirmSave(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.pendingPreview = null; this.pendingSave = null; },
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.period_table_save_preview_title'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ top: 24, left: 24, right: 24 });

          Column() {
            Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_summary').id, this.pendingBoundCount,
              this.pendingPreview?.changedCourses.length ?? 0, this.pendingPreview?.unchangedCount ?? 0))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');

            // 逐课旧时间→新时间 (§5.2) + 变化节次标注, 最多列 8 行防溢出
            ForEach(this.pendingPreview?.changedCourses.slice(0, 8) ?? [],
              (change: PeriodCourseChange) => {
                Text(`${change.courseName}(${nodesTag(change.changedNodes, getContext(this))}): ${change.oldTime.length > 0 ? change.oldTime : '?'} → ${change.newTime.length > 0 ? change.newTime : '?'}`)
                  .fontSize(12)
                  .fontColor(colors(this.isDark).onSurface)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .margin({ top: SettingsLayout.descriptionGap });
              }, (change: PeriodCourseChange, index: number) => `${index}-${change.courseName}-${nodesTag(change.changedNodes, getContext(this))}`);

            if ((this.pendingPreview?.changedCourses.length ?? 0) > 8) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_more').id, (this.pendingPreview?.changedCourses.length ?? 0) - 8))
                .fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%')
                .margin({ top: SettingsLayout.descriptionGap });
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ top: 14, left: 24, right: 24 });

          // kt:352-368: Spacer(descriptionGap) + DialogActionButtons(confirm=preview_confirm, dismiss=cancel)
          Row().height(SettingsLayout.descriptionGap);
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.period_table_preview_confirm')),
            onConfirm: (): void => { this.confirmSave(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.pendingPreview = null; this.pendingSave = null; },
            isDark: this.isDark
          })
            .padding({ left: 24, right: 24, top: 8, bottom: 24 });
        }
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .borderRadius(SleepyShapes.extraLarge)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#20000000' })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%');
  }

  // ── 删除确认弹窗 (同时说明绑定课表的作息保留方式) ──
  @Builder
  DeleteConfirmDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor(dialogShellScrim(this.dockTheme === DOCK_THEME_LIQUID_GLASS, this.isDark))
        .onClick(() => { this.showDeleteConfirm = false; });

      if (dialogActionsInConfirmSlot(this.dockTheme === DOCK_THEME_LIQUID_GLASS)) {
        // glass 壳 (PeriodTableEditScreen.kt:441-478): actions 在 confirm 槽 (kt:475),
        // text 尾 Spacer+actions 仅 classic (kt:469)
        Column() {
          Column() {
            Text($r('app.string.period_table_delete_confirm'))
              .fontSize(dialogTitleFontSize(true))
              .lineHeight(dialogTitleLineHeight(true))
              .fontWeight(dialogTitleWeight(true))
              .fontColor(colors(this.isDark).onSurface)
              .width('100%')
              .margin({ bottom: dialogTitleGap(true) });
            Column({ space: SettingsLayout.descriptionGap }) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_delete_msg_body').id, this.periodTable?.name ?? ''))
                .fontSize(dialogBodyFontSize(true))
                .lineHeight(dialogBodyLineHeight(true))
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%');

              if (this.boundCount() > 0) {
                Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_delete_bound_hint').id, this.boundCount()))
                  .fontSize(dialogBodyFontSize(true))
                  .lineHeight(dialogBodyLineHeight(true))
                  .fontColor(colors(this.isDark).onSurfaceVariant)
                  .width('100%');
              }
              if (this.boundCount() > 0 && (this.periodTable?.comboScheduleJson ?? '').trim() !== '') {
                Text($r('app.string.period_table_delete_seasonal_hint'))
                  .fontSize(dialogBodyFontSize(true))
                  .lineHeight(dialogBodyLineHeight(true))
                  .fontColor(colors(this.isDark).error)
                  .width('100%');
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start);
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(dialogContentPadding(true));
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
            onConfirm: (): void => { this.deletePeriodTable(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDeleteConfirm = false; },
            destructive: true,
            isDark: this.isDark
          })
            .width('100%');
        }
        .width(dialogShellWidth(true))
        .constraintSize({ maxWidth: dialogShellMaxWidth(true) })
        .backgroundColor(dialogShellBackground(true, this.isDark))
        .backgroundBlurStyle(dialogShellBlur(true), dialogBlurOptions(this.isDark))
        .borderRadius(dialogShellRadius(true))
        .margin({ left: 24, right: 24 })
        .onClick((): void => {});
      } else {
        Column() {
          Text($r('app.string.period_table_delete_confirm'))
            .fontSize(SleepyTypography.titleLarge.fontSize)
            .fontColor(colors(this.isDark).onSurface)
            .width('100%')
            .padding({ top: 24, left: 24, right: 24 });

          Column() {
            Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_delete_msg_body').id, this.periodTable?.name ?? ''))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%');

            if (this.boundCount() > 0) {
              Text(getContext(this).resourceManager.getStringSync($r('app.string.period_table_delete_bound_hint').id, this.boundCount()))
                .fontSize(14)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%')
                .margin({ top: SettingsLayout.descriptionGap });
            }
            if (this.boundCount() > 0 && (this.periodTable?.comboScheduleJson ?? '').trim() !== '') {
              Text($r('app.string.period_table_delete_seasonal_hint'))
                .fontSize(14)
                .fontColor(colors(this.isDark).error)
                .width('100%')
                .margin({ top: SettingsLayout.descriptionGap });
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ top: 14, left: 24, right: 24 });

          // kt:414-431: Spacer(descriptionGap) + DialogActionButtons(confirm=delete, dismiss=cancel, destructive)
          Row().height(SettingsLayout.descriptionGap);
          DialogActionButtons({
            confirmText: getContext(this).resourceManager.getStringSync($r('app.string.delete')),
            onConfirm: (): void => { this.deletePeriodTable(); },
            dismissText: getContext(this).resourceManager.getStringSync($r('app.string.cancel')),
            onDismiss: (): void => { this.showDeleteConfirm = false; },
            destructive: true,
            isDark: this.isDark
          })
            .padding({ left: 24, right: 24, top: 8, bottom: 24 });
        }
        .width('84%')
        .constraintSize({ maxWidth: dialogShellMaxWidth(false) })
        .borderRadius(SleepyShapes.extraLarge)
        .backgroundColor(colors(this.isDark).surfaceContainerHigh)
        .shadow({ radius: 16, color: '#20000000' })
        .onClick((): void => {});
      }
    }
    .width('100%').height('100%');
  }

  // ── 复制命名弹窗 ──
  @Builder
  CopyDialog() {
    CopyNameDialog({
      title: getContext(this).resourceManager.getStringSync($r('app.string.period_table_copy_dialog_title')),
      name: this.copyName,
      nameLabel: getContext(this).resourceManager.getStringSync($r('app.string.period_table_name_label')),
      nameTaken: this.copyNameTaken(),
      isDark: this.isDark,
      onNameChange: (value: string) => { this.copyName = value; },
      onConfirm: () => { this.confirmCopy(); },
      onDismiss: () => { this.showCopyDialog = false; }
    });
  }
}

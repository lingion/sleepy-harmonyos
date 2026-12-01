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
 *   - 删除时提示绑定课表的作息保留方式
 *   - 复制: 弹命名框, 确认后才落库, 成功回管理页
 *
 * 路由参数: periodTableId (有则是编辑, 无则是新建)
 */
import { router, promptAction } from '@kit.ArkUI';
import { Context } from '@kit.AbilityKit';
import { TimeSlotRow, SmartPeriodConfig, BreakOption, DEFAULT_TIME_JSON } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { TimeTableEntity, CourseEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { AppPrefs } from '../utils/AppPrefs';
import { SleepyThemeContext, colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { TimeSlotEditor } from '../components/TimeSlotEditor';
import { CopyNameDialog } from '../components/CopyNameDialog';
import { PeriodTableShareSheet } from '../components/PeriodTableShareSheet';
import { PeriodTableExport } from '../parser/SleepyNativeExporter';
import { isTableNameTaken, suggestUniqueName } from './PeriodTablesPage';

/**
 * 校验结果 — 等同 Android TimeTableUtils.PeriodValidationResult。
 * kind: 'valid' | 'empty' | 'invalidFormat' | 'endBeforeStart' | 'duplicateNode' | 'overlap'
 */
export class PeriodValidationResult {
  kind: string = 'valid';
  node: number = 0;
  rawStart: string = '';
  rawEnd: string = '';
  prevNode: number = 0;
  prevEnd: string = '';
  nextNode: number = 0;
  nextStart: string = '';

  constructor(kind: string = 'valid') {
    this.kind = kind;
  }

  /**
   * 错误文案 — 照抄 Android PeriodValidationResult.errorMessage 的中文兜底分支
   * 文案经传入的 Context 取本地化资源(类内无组件上下文)
   */
  errorMessage(ctx: Context): string {
    if (this.kind === 'empty') {
      return ctx.resourceManager.getStringByNameSync('period_validation_empty');
    }
    if (this.kind === 'invalidFormat') {
      return ctx.resourceManager.getStringByNameSync('period_validation_invalid_format', this.node);
    }
    if (this.kind === 'endBeforeStart') {
      return ctx.resourceManager.getStringByNameSync('period_validation_end_before_start', this.node, this.rawStart, this.rawEnd);
    }
    if (this.kind === 'duplicateNode') {
      return ctx.resourceManager.getStringByNameSync('period_validation_duplicate_node', this.node);
    }
    if (this.kind === 'overlap') {
      return ctx.resourceManager.getStringByNameSync('period_validation_overlap', this.prevNode, this.prevEnd, this.nextNode, this.nextStart);
    }
    return '';
  }
}

/** HH:mm 解析成当天分钟数; 格式不合返回 -1 */
function parseClock(raw: string): number {
  const value = raw.trim();
  const pattern: RegExp = new RegExp('^(?:[01]\\d|2[0-3]):[0-5]\\d$');
  if (!pattern.test(value)) {
    return -1;
  }
  const parts = value.split(':');
  return parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10);
}

/**
 * 校验节次行 — 身份、分钟钟点与时序, 不猜授课时长。
 * 等同 Android TimeTableUtils.validatePeriodRows。
 */
export function validatePeriodRows(rows: TimeSlotRow[]): PeriodValidationResult {
  if (rows.length === 0) {
    return new PeriodValidationResult('empty');
  }
  const seen: Set<number> = new Set<number>();
  const starts: number[] = [];
  const ends: number[] = [];
  const sortedNodes: number[] = [];
  for (const row of rows) {
    if (seen.has(row.node)) {
      const dup = new PeriodValidationResult('duplicateNode');
      dup.node = row.node;
      return dup;
    }
    seen.add(row.node);
    const start = parseClock(row.start);
    const end = parseClock(row.end);
    if (start < 0 || end < 0) {
      const bad = new PeriodValidationResult('invalidFormat');
      bad.node = row.node;
      bad.rawStart = row.start;
      bad.rawEnd = row.end;
      return bad;
    }
    if (end <= start) {
      const bad = new PeriodValidationResult('endBeforeStart');
      bad.node = row.node;
      bad.rawStart = row.start;
      bad.rawEnd = row.end;
      return bad;
    }
    starts.push(start);
    ends.push(end);
    sortedNodes.push(row.node);
  }
  // 按 node 升序做时序重叠检查 (等同 Android sortedBy { it.first.node })
  const order: number[] = sortedNodes.map((_v: number, i: number): number => i);
  order.sort((a: number, b: number): number => sortedNodes[a] - sortedNodes[b]);
  for (let i = 0; i < order.length - 1; i++) {
    const prev = order[i];
    const next = order[i + 1];
    if (starts[next] < ends[prev]) {
      const conflict = new PeriodValidationResult('overlap');
      conflict.prevNode = sortedNodes[prev];
      conflict.prevEnd = rows[prev].end;
      conflict.nextNode = sortedNodes[next];
      conflict.nextStart = rows[next].start;
      return conflict;
    }
  }
  return new PeriodValidationResult('valid');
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
  const oldRows = TimeTableUtils.parseTimeSlotRows(oldTimeJson);
  const newRows = TimeTableUtils.parseTimeSlotRows(newTimeJson);

  for (const course of courses) {
    // 自定义时间的课起止照旧, 不参与解释
    if (course.ownTime || course.isIrregularTime) {
      continue;
    }
    const endNode = course.startNode + course.step - 1;
    const changedNodes: number[] = [];
    for (let n = course.startNode; n <= endNode; n++) {
      const oldRow = oldRows.find((r: TimeSlotRow): boolean => r.node === n);
      const newRow = newRows.find((r: TimeSlotRow): boolean => r.node === n);
      const oldKey = oldRow === undefined ? '' : `${oldRow.start}-${oldRow.end}`;
      const newKey = newRow === undefined ? '' : `${newRow.start}-${newRow.end}`;
      if (oldKey !== newKey) {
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
    const oldFirst = oldRows.find((r: TimeSlotRow): boolean => r.node === course.startNode);
    const oldLast = oldRows.find((r: TimeSlotRow): boolean => r.node === endNode);
    const newFirst = newRows.find((r: TimeSlotRow): boolean => r.node === course.startNode);
    const newLast = newRows.find((r: TimeSlotRow): boolean => r.node === endNode);
    change.oldTime = (oldFirst !== undefined && oldLast !== undefined)
      ? `${oldFirst.start}-${oldLast.end}` : '?';
    change.newTime = (newFirst !== undefined && newLast !== undefined)
      ? `${newFirst.start}-${newLast.end}` : '?';
    preview.changedCourses.push(change);
  }
  return preview;
}

/** 节次编号区间的展示文案 — 单节 "第3节", 多节 "第3-5节" (文案取本地化资源) */
function nodesTag(changedNodes: number[], ctx: Context): string {
  if (changedNodes.length === 0) {
    return '';
  }
  if (changedNodes.length === 1) {
    return ctx.resourceManager.getStringByNameSync('course_node_format', `${changedNodes[0]}`);
  }
  return ctx.resourceManager.getStringByNameSync('section_node_format', changedNodes[0], changedNodes[changedNodes.length - 1]);
}

@Entry
@Component
struct PeriodTableEditPage {
  @State name: string = '';
  @State slotRows: TimeSlotRow[] = [];
  @State smartConfig: SmartPeriodConfig = new SmartPeriodConfig();
  @State timeSlotsExpanded: boolean = true;
  @State error: string = '';
  @State saving: boolean = false;
  /** 预览态 — 非 null 时显示确认弹窗, 确认才落库 */
  @State pendingPreview: PeriodTablePreview | null = null;
  @State pendingBoundCount: number = 0;
  @State showDeleteConfirm: boolean = false;
  /** 删除守卫拦截弹窗 (对齐 Android 删除守卫: 被绑定作息表禁止删除) */
  @State showDeleteBlocked: boolean = false;
  /** 拦截弹窗展示的绑定数 */
  @State blockedBoundCount: number = 0;
  @State showCopyDialog: boolean = false;
  @State copyName: string = '';
  /** 分享格式选择弹窗 — 对齐 Android PeriodTableEditScreen 的 showShareSheet */
  @State showShareSheet: boolean = false;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';

  private periodTableId: number = 0;
  private isNew: boolean = true;
  private repo: ScheduleRepository | null = null;
  private periodTable: PeriodTableEntity | null = null;
  private allPeriodTables: PeriodTableEntity[] = [];
  private allTables: TimeTableEntity[] = [];

  async aboutToAppear(): Promise<void> {
    try {
      const params = router.getParams() as Record<string, Object>;
      this.periodTableId = (params?.['periodTableId'] as number) ?? 0;

      await AppPrefs.init(getContext(this));
      const themeKey = AppPrefs.getThemeKey();
      SleepyThemeContext.fromPrefs(this.isDark, themeKey);
      const db = await SleepyDatabase.init(getContext(this));
      this.repo = new ScheduleRepository(db);

      if (this.periodTableId > 0) {
        this.isNew = false;
        this.periodTable = await this.repo.getPeriodTable(this.periodTableId);
        if (this.periodTable) {
          this.name = this.periodTable.name;
          this.slotRows = TimeTableUtils.parseTimeSlotRows(this.periodTable.timeJson);
          this.smartConfig = this.decodeSmartConfig(this.periodTable.smartConfigJson, this.slotRows);
        } else {
          this.error = getContext(this).resourceManager.getStringSync($r('app.string.edit_table_not_found'));
        }
      } else {
        // 新建模式 — 默认 12 节课的空白作息表
        this.isNew = true;
        this.slotRows = TimeTableUtils.parseTimeSlotRows(DEFAULT_TIME_JSON);
        this.smartConfig = this.decodeSmartConfig('', this.slotRows);
      }

      await this.loadNames();
    } catch (e) {
      console.error('PeriodTableEditPage: error', e);
      this.error = e instanceof Error ? e.message : String(e);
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
   * 手动改行后 smartConfig 同步重播种 — stored 仍能 derive 当前行则定点保留,
   * 否则按行重推断; 不可推断保持旧值。
   * 等同 Android resolveAutoPeriodConfig (简化: 无 edgeClass 概念)。
   */
  private resolveAutoConfig(rows: TimeSlotRow[], stored: SmartPeriodConfig | null): SmartPeriodConfig | null {
    if (rows.length === 0) {
      return null;
    }
    if (stored !== null) {
      const derived = stored.derive();
      if (derived.length === rows.length) {
        let matches = true;
        for (let i = 0; i < rows.length; i++) {
          if (derived[i].node !== rows[i].node ||
            derived[i].start !== rows[i].start ||
            derived[i].end !== rows[i].end) {
            matches = false;
            break;
          }
        }
        if (matches) {
          return stored;
        }
      }
    }
    return this.inferSmartConfig(rows, stored);
  }

  /**
   * 从手动行推断自动节次配置 — 等同 Android TimeTableUtils.inferSmartPeriodConfig 的核心部分。
   * 不可推断 (时间不成序/格式错/时长非正) 时返回 null。
   */
  private inferSmartConfig(rows: TimeSlotRow[], previous: SmartPeriodConfig | null): SmartPeriodConfig | null {
    const standard = rows.slice().sort((a: TimeSlotRow, b: TimeSlotRow): number => a.node - b.node);
    if (standard.length === 0 || standard[0].node !== 1) {
      return null;
    }
    for (let i = 0; i < standard.length; i++) {
      if (standard[i].node !== i + 1) {
        return null;
      }
    }
    const durations: number[] = [];
    const starts: number[] = [];
    const ends: number[] = [];
    for (const row of standard) {
      const start = parseClock(row.start);
      const end = parseClock(row.end);
      if (start < 0 || end < 0 || end <= start) {
        return null;
      }
      starts.push(start);
      ends.push(end);
      durations.push(end - start);
    }
    for (let i = 1; i < standard.length; i++) {
      if (starts[i] < ends[i - 1]) {
        return null;
      }
    }
    // 众数时长 = 主课长
    let primaryMinutes = durations[0];
    let best = 0;
    for (const d of durations) {
      let count = 0;
      for (const other of durations) {
        if (other === d) {
          count++;
        }
      }
      if (count > best) {
        best = count;
        primaryMinutes = d;
      }
    }
    // 课间时长 = 相邻节次之间的空隙
    const transitionMinutes: number[] = [];
    for (let i = 1; i < standard.length; i++) {
      transitionMinutes.push(starts[i] - ends[i - 1]);
    }
    const breakMinutes: number[] = [];
    for (const m of transitionMinutes) {
      if (m > 0 && breakMinutes.indexOf(m) < 0) {
        breakMinutes.push(m);
      }
    }
    const config = new SmartPeriodConfig();
    config.startTime = standard[0].start.trim().substring(0, 5);
    config.periodMinutes = primaryMinutes;
    config.totalPeriods = standard.length;
    // 课间模板 — 大课间 = 比最短课间长的那个
    let minBreak = breakMinutes.length > 0 ? breakMinutes[0] : 0;
    for (const m of breakMinutes) {
      if (m < minBreak) {
        minBreak = m;
      }
    }
    const breaks = breakMinutes.map((minutes: number): BreakOption =>
      new BreakOption({ minutes: minutes, isLong: minutes > minBreak }));
    config.breaks = breaks;
    const assignments: (number | null)[] = [];
    for (const m of transitionMinutes) {
      if (m <= 0) {
        assignments.push(null);
      } else {
        assignments.push(breakMinutes.indexOf(m));
      }
    }
    config.transitionAssignments = assignments;
    return config;
  }

  /**
   * 只在自动配置能推导出当前保存的手动行时才落 smartConfigJson,
   * 否则落空串 (= 手动模式)。
   * 等同 Android encodeMatchingSmartPeriodConfig。
   */
  private encodeMatchingSmartPeriodConfig(rows: TimeSlotRow[], stored: SmartPeriodConfig): string {
    const resolved = this.resolveAutoConfig(rows, stored);
    if (resolved === null) {
      return '';
    }
    // 推导结果必须与手动行逐节一致, 否则视为不可用配置
    const derived = resolved.derive();
    if (derived.length !== rows.length) {
      return '';
    }
    for (let i = 0; i < rows.length; i++) {
      if (derived[i].node !== rows[i].node ||
        derived[i].start !== rows[i].start ||
        derived[i].end !== rows[i].end) {
        return '';
      }
    }
    return resolved.toJson();
  }

  /**
   * 名称是否已被占用 (课表 ∪ 作息表 全域互斥)。
   * 编辑场景排除自己 — 自己占自己的名字不算撞
   * (等同 Android isTableNameTaken 的 excludePeriodTableId 语义)。
   */
  private nameTaken(): boolean {
    const candidate = this.name.trim();
    if (candidate === '') {
      return false;
    }
    const tableNames = this.allTables.map((t: TimeTableEntity): string => t.name);
    const periodNames = this.allPeriodTables
      .filter((p: PeriodTableEntity): boolean => this.periodTable === null || p.id !== this.periodTable.id)
      .map((p: PeriodTableEntity): string => p.name);
    return isTableNameTaken(candidate, tableNames, periodNames);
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

  /** 节次行变化 — 同步重播种 smartConfig */
  private onRowsChange(newRows: TimeSlotRow[]): void {
    this.slotRows = newRows;
    const resolved = this.resolveAutoConfig(newRows, this.smartConfig);
    if (resolved !== null) {
      this.smartConfig = resolved;
    }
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
    try {
      if (!this.repo) {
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
      this.pendingPreview = previewPeriodTableChange(oldTimeJson, newTimeJson, allCourses);
      this.pendingBoundCount = this.boundCount();
    } catch (e) {
      console.error('PeriodTableEditPage: prepareSave failed', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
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
      this.pendingPreview = null;

      const newTimeJson = TimeTableUtils.buildTimeJsonFromRows(this.slotRows);
      const smartConfigJson = this.encodeMatchingSmartPeriodConfig(this.slotRows, this.smartConfig);
      const finalName = this.name.trim() === ''
        ? (this.periodTable !== null ? this.periodTable.name : getContext(this).resourceManager.getStringSync($r('app.string.pg_new_period_table_name')))
        : this.name.trim();

      if (this.periodTable === null) {
        // 新建
        const created = new PeriodTableEntity({
          name: finalName,
          nodesPerDay: Math.max(this.slotRows.length, 1),
          timeJson: newTimeJson,
          smartConfigJson: smartConfigJson,
          createdAt: 0,
          updatedAt: 0
        });
        await this.repo.insertPeriodTable(created);
      } else {
        // 编辑 — 不可变替换, 保留 id / createdAt / comboScheduleJson
        const updated = new PeriodTableEntity({
          id: this.periodTable.id,
          name: finalName,
          nodesPerDay: Math.max(this.slotRows.length, 1),
          timeJson: newTimeJson,
          smartConfigJson: smartConfigJson,
          comboScheduleJson: this.periodTable.comboScheduleJson,
          createdAt: this.periodTable.createdAt,
          updatedAt: this.periodTable.updatedAt
        });
        await this.repo.updatePeriodTable(updated);
      }
      this.saving = false;
      router.back();
    } catch (e) {
      console.error('PeriodTableEditPage: confirmSave failed', e);
      this.saving = false;
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  /** 删除确认 — 绑定课表的作息在仓库事务内保留 */
  private async deletePeriodTable(): Promise<void> {
    try {
      if (!this.repo || this.periodTable === null) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_not_deletable')));
      }
      const ok: boolean = await this.repo.deletePeriodTable(this.periodTable.id);
      this.showDeleteConfirm = false;
      if (!ok) {
        // 删除守卫拦截 — 仍有课表绑定本表, 禁止删除; 弹拦截提示, 停在本页
        // (对齐 Android PeriodTableEditScreen.kt:425-435 检查返回值 + 448-465 拦截弹窗)
        this.blockedBoundCount = await this.repo.boundTableCount(this.periodTable.id);
        this.showDeleteBlocked = true;
        return;
      }
      router.back();
    } catch (e) {
      console.error('PeriodTableEditPage: deletePeriodTable failed', e);
      this.showDeleteConfirm = false;
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  /** 复制 — 先命名, 确认后才落库; 成功后回管理页 */
  private async confirmCopy(): Promise<void> {
    try {
      if (!this.repo || this.periodTable === null) {
        throw new Error(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_not_copyable')));
      }
      const candidate = this.copyName.trim();
      // 撞名拦截 — Android copyPeriodTableAs 撞名返回 -2 (不落库)
      if (this.copyNameTaken()) {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.period_table_name_taken')) });
        return;
      }
      const newId = await this.repo.copyPeriodTableAs(this.periodTable.id, candidate);
      if (newId > 0) {
        this.showCopyDialog = false;
        router.back();
      } else {
        promptAction.showToast({ message: getContext(this).resourceManager.getStringSync($r('app.string.pg_period_copy_failed')) });
      }
    } catch (e) {
      console.error('PeriodTableEditPage: confirmCopy failed', e);
      this.error = e instanceof Error ? e.message : String(e);
    }
  }

  build() {
    Stack() {
      Column() {
        // ── TopAppBar: 返回 + 标题 ──
        Row() {
          Image($r('sys.symbol.chevron_left'))
            .width(24).height(24).fillColor(colors(this.isDark).onBackground)
            .onClick(() => router.back());
          Text($r('app.string.edit_table_time_slots'))
            .fontSize(18).fontWeight(FontWeight.Bold)
            .fontColor(colors(this.isDark).onBackground)
            .margin({ left: 8 });
          Blank();
          // 分享作息表 (原生格式 / JSON 二选一) — 对齐 Android PeriodTableEditScreen
          // 顶栏 actions 里的 Share 图标 → showShareSheet
          Image($r('sys.symbol.share'))
            .width(22).height(22)
            .fillColor(colors(this.isDark).onBackground)
            .padding(6)
            .onClick(() => { this.showShareSheet = true; });
          // 复制按钮 (v1.0.56 T8: 复制先弹命名框, 确认后才落库)
          Image($r('sys.symbol.square_on_square_fill'))
            .width(22).height(22)
            .fillColor(colors(this.isDark).onBackground)
            .padding(6)
            .onClick(() => { this.startCopy(); });
        }.width('100%').padding(16);

        Scroll() {
          Column({ space: 14 }) {
            Row().height(2);

            // ── 名称输入框 ──
            Column() {
              Text($r('app.string.period_table_name_label'))
                .fontSize(12)
                .fontColor(colors(this.isDark).onSurfaceVariant)
                .width('100%')
                .margin({ bottom: 6 });

              TextInput({ text: this.name, placeholder: $r('app.string.period_table_name_label') })
                .fontSize(15)
                .fontColor(colors(this.isDark).onSurface)
                .placeholderColor(colors(this.isDark).onSurfaceVariant)
                .backgroundColor(colors(this.isDark).surfaceContainerLowest)
                .borderRadius(18)
                .border({
                  width: 1,
                  color: this.nameTaken() ? colors(this.isDark).error : '#00000000'
                })
                .padding(16)
                .width('100%')
                .onChange((value: string) => { this.name = value; });

              if (this.nameTaken()) {
                Text($r('app.string.period_table_name_taken'))
                  .fontSize(12)
                  .fontColor(colors(this.isDark).error)
                  .width('100%')
                  .margin({ top: 6 });
              }
            }
            .width('100%')
            .padding(16)
            .borderRadius(22)
            .backgroundColor(colors(this.isDark).surfaceContainer);

            // ── 节次时间表 (可折叠) ──
            Column() {
              Row() {
                Column() {
                  Text($r('app.string.edit_table_time_slots'))
                    .fontSize(16).fontWeight(FontWeight.Medium)
                    .fontColor(colors(this.isDark).onSurface);
                  Text(getContext(this).resourceManager.getStringSync($r('app.string.pg_period_slots_toggle', this.slotRows.length,
                    this.timeSlotsExpanded
                      ? getContext(this).resourceManager.getStringSync($r('app.string.collapse'))
                      : getContext(this).resourceManager.getStringSync($r('app.string.expand')))))
                    .fontSize(12)
                    .fontColor(colors(this.isDark).onSurfaceVariant);
                }.alignItems(HorizontalAlign.Start).layoutWeight(1);

                Text(this.timeSlotsExpanded ? '▲' : '▼')
                  .fontSize(14).fontColor(colors(this.isDark).onSurfaceVariant);
              }
              .width('100%')
              .padding(16)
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
            .borderRadius(22)
            .backgroundColor(colors(this.isDark).surfaceContainer);

            if (this.error) {
              Text(this.error)
                .fontSize(13)
                .fontColor(colors(this.isDark).error)
                .padding({ left: 4 });
            }

            // ── 保存按钮 ──
            Row() {
              Image($r('sys.symbol.checkmark'))
                .width(18).height(18).fillColor(colors(this.isDark).onPrimary);
              Text($r('app.string.edit_table_save'))
                .fontSize(15).fontColor(colors(this.isDark).onPrimary).fontWeight(FontWeight.Medium);
            }
            .width('100%').height(52)
            .justifyContent(FlexAlign.Center)
            .borderRadius(18)
            .backgroundColor(this.saving
              ? colors(this.isDark).surfaceContainerHigh
              : colors(this.isDark).primary)
            .onClick(() => { this.prepareSave(); });

            // ── 删除按钮 (v1.0.56 T7: 删除入口在编辑页底部) ──
            if (!this.isNew) {
              Row() {
                Image($r('sys.symbol.trash'))
                  .width(18).height(18).fillColor(colors(this.isDark).onErrorContainer);
                Text($r('app.string.period_table_delete_confirm'))
                  .fontSize(15).fontColor(colors(this.isDark).onErrorContainer).fontWeight(FontWeight.Medium);
              }
              .width('100%').height(48)
              .justifyContent(FlexAlign.Center)
              .borderRadius(18)
              .backgroundColor(colors(this.isDark).errorContainer)
              .onClick(() => { this.showDeleteConfirm = true; });
            }

            Row().height(28);
          }.width('100%').padding({ left: 16, right: 16 });
        }
        .layoutWeight(1).scrollBar(BarState.Off);
      }
      .width('100%').height('100%').backgroundColor(colors(this.isDark).background);

      // ── 保存前预览确认弹窗 (§9 决策 3) ──
      if (this.pendingPreview !== null) {
        this.SavePreviewDialog();
      }

      // ── 删除确认弹窗 ──
      if (this.showDeleteConfirm) {
        this.DeleteConfirmDialog();
      }

      // ── 删除拦截弹窗 (对齐 Android PeriodTableEditScreen.kt:448-465 删除守卫拦截提示) ──
      if (this.showDeleteBlocked) {
        this.DeleteBlockedDialog();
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
      PeriodTableShareSheet({
        periodTable: this.shareExportModel(),
        visible: this.showShareSheet,
        isDark: this.isDark,
        onDismiss: () => { this.showShareSheet = false; }
      });
    }
  }

  // ── 分享用的作息表导出模型 (当前编辑中的这份, 未保存的改动也在内) ──
  private shareExportModel(): PeriodTableExport | null {
    const pt: PeriodTableEntity | null = this.periodTable;
    const name: string = this.name.trim() !== ''
      ? this.name.trim()
      : (pt !== null ? pt.name : getContext(this).resourceManager.getStringSync($r('app.string.pg_new_period_table_name')));
    return new PeriodTableExport(
      pt !== null ? pt.id : 0,
      name,
      Math.max(this.slotRows.length, 1),
      TimeTableUtils.buildTimeJsonFromRows(this.slotRows)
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
        .backgroundColor('#00000040')
        .onClick(() => { this.pendingPreview = null; });

      Column() {
        Text($r('app.string.period_table_save_preview_title'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 24, left: 24, right: 24 });

        Column() {
          Text($r('app.string.period_table_preview_summary', this.pendingBoundCount,
            this.pendingPreview?.changedCourses.length ?? 0, this.pendingPreview?.unchangedCount ?? 0))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');

          // 逐课旧时间→新时间 (§5.2) + 变化节次标注, 最多列 8 行防溢出
          ForEach(this.pendingPreview?.changedCourses.slice(0, 8) ?? [],
            (change: PeriodCourseChange) => {
              Text(`${change.courseName}(${nodesTag(change.changedNodes, getContext(this))}): ${change.oldTime} → ${change.newTime}`)
                .fontSize(12)
                .fontColor(colors(this.isDark).onSurface)
                .width('100%')
                .margin({ top: 6 });
            }, (change: PeriodCourseChange) => `${change.courseName}-${nodesTag(change.changedNodes, getContext(this))}`);

          if ((this.pendingPreview?.changedCourses.length ?? 0) > 8) {
            Text($r('app.string.period_table_preview_more', (this.pendingPreview?.changedCourses.length ?? 0) - 8))
              .fontSize(12)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%')
              .margin({ top: 6 });
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 14, left: 24, right: 24 });

        Row({ space: 12 }) {
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.pendingPreview = null; });

          Button($r('app.string.period_table_preview_confirm'))
            .fontSize(14).fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.confirmSave(); });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  // ── 删除确认弹窗 (同时说明绑定课表的作息保留方式) ──
  @Builder
  DeleteConfirmDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick(() => { this.showDeleteConfirm = false; });

      Column() {
        Text($r('app.string.period_table_delete_confirm'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 24, left: 24, right: 24 });

        Column() {
          Text($r('app.string.period_table_delete_msg_body', this.periodTable?.name ?? ''))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');

          if (this.boundCount() > 0) {
            Text($r('app.string.period_table_delete_bound_hint', this.boundCount()))
              .fontSize(14)
              .fontColor(colors(this.isDark).onSurfaceVariant)
              .width('100%')
              .margin({ top: 8 });
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 14, left: 24, right: 24 });

        Row({ space: 12 }) {
          Button($r('app.string.cancel'))
            .fontSize(14).fontColor(colors(this.isDark).onSurface)
            .backgroundColor(colors(this.isDark).surfaceContainerHigh)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDeleteConfirm = false; });

          Button($r('app.string.delete'))
            .fontSize(14).fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).error)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.deletePeriodTable(); });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
    }
    .width('100%').height('100%');
  }

  // ── 删除拦截弹窗 — 对齐 Android PeriodTableEditScreen.kt:448-465:
  //    被课表绑定的作息表禁止删除, 弹「仍有 N 张课表绑着本表」拦截提示 ──
  @Builder
  DeleteBlockedDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#00000040')
        .onClick(() => { this.showDeleteBlocked = false; });

      Column() {
        Text($r('app.string.period_table_delete_confirm'))
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor(colors(this.isDark).onSurface)
          .width('100%')
          .padding({ top: 24, left: 24, right: 24 });

        Column() {
          Text($r('app.string.period_table_delete_blocked', this.blockedBoundCount))
            .fontSize(14)
            .fontColor(colors(this.isDark).onSurfaceVariant)
            .width('100%');
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 14, left: 24, right: 24 });

        Row({ space: 12 }) {
          Button($r('app.string.ok'))
            .fontSize(14).fontColor(colors(this.isDark).onPrimary)
            .backgroundColor(colors(this.isDark).primary)
            .borderRadius(12)
            .layoutWeight(1)
            .onClick(() => { this.showDeleteBlocked = false; });
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 20, bottom: 24 });
      }
      .width('84%')
      .borderRadius(24)
      .backgroundColor(colors(this.isDark).surfaceContainerHighest)
      .shadow({ radius: 16, color: '#00000020' });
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

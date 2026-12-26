/**
 * 新表导入落库 — 对齐 Android ImportSheet.kt 文件级 applyNewTableImport + usableComboScheduleJson。
 * ImportSheet (粘贴/文件/现有课表加课) 与 JwImportPage (教务直连) 共用同一条落库路径。
 */
import { CourseEntity, TimeTableEntity, TimeSlotRow } from '../model/ScheduleData';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { ScheduleRepository } from '../model/ScheduleRepository';
import { DateUtils } from './DateUtils';
import { parseTimeSlotRows } from './TimeTableUtils';
import { ParsedPeriodTable } from '../parser/SleepyNativeParser';
import { validateSchedule } from '../model/EffectivePeriodResolver';
import { selectIncoming } from './CourseImportPolicy';
import { ReplaceSource, replacedMaxWeek } from './ImportReplace';
import { daysWithHiddenLayers } from '../components/ConflictLayout';

/** 入参面 — ImportPreview (ImportSheet) 与教务直连组装对象共同满足的解析结果字段 */
export interface NewTableImportSource {
  courses: CourseEntity[];
  maxWeek: number;
  nodesPerDay: number;
  importSourceJson: string;
  jwSchoolSourceJson: string;
  comboScheduleJson: string;
  periodTable: ParsedPeriodTable | null;
  groupIdsAuthoritative: boolean;
}

/**
 * 外部内容可以追加到哪张课表: 当前选中的, 否则默认, 再否则第一张 (即课表页正在显示的那张)。
 * 对齐 Android externalAppendTarget。
 */
export async function externalAppendTarget(
  repo: ScheduleRepository,
  currentId: number | null
): Promise<TimeTableEntity | null> {
  if (currentId !== null) {
    const current: TimeTableEntity | null = await repo.getTable(currentId);
    if (current !== null) { return current; }
  }
  const fallback: TimeTableEntity | null = await repo.getDefaultTable();
  if (fallback !== null) { return fallback; }
  const tables: TimeTableEntity[] = await repo.getAllTables();
  return tables.length > 0 ? tables[0] : null;
}

/** 重叠提示要用的预览字段 */
export interface OverlapPreview extends NewTableImportSource {
  /** 目标课表现有课程; 新建流为空 */
  existingCourses: CourseEntity[];
  /** 冲突判定用的有效作息 */
  effectiveTimeJson: string;
}

/** 这次导入之后超过两层的星期; 追加时只列新造成的。对齐 Android newlyOverlappedDays。 */
export function newlyOverlappedDays(
  preview: OverlapPreview,
  appendConflicts: boolean,
  comparesExisting: boolean
): number[] {
  const timeJson: string = preview.effectiveTimeJson;
  if (!comparesExisting) { return daysWithHiddenLayers(preview.courses, timeJson); }
  const existing: CourseEntity[] = preview.existingCourses;
  const added: CourseEntity[] = selectIncoming(preview.courses, existing, appendConflicts, timeJson);
  const before: number[] = daysWithHiddenLayers(existing, timeJson);
  return daysWithHiddenLayers(existing.concat(added), timeJson)
    .filter((day: number): boolean => before.indexOf(day) < 0);
}

/** usableComboScheduleJson — 组合规则与确认作息不兼容时丢弃组合, 不阻断导入 (Android ImportSheet.kt 文件级) */
export function usableComboScheduleJson(confirmedTimeJson: string, comboScheduleJson: string): string {
  if (comboScheduleJson.trim().length === 0) { return ''; }
  try {
    validateSchedule(confirmedTimeJson, comboScheduleJson);
    return comboScheduleJson;
  } catch (e) {
    console.warn('[ImportApplier] combo schedule unusable, dropped: ' + String(e));
    return '';
  }
}

/** 确认框填好的课表与作息, 新建和覆盖共用 */
interface ConfirmedImport {
  table: TimeTableEntity;
  /** 绑定共享作息时为空 */
  periodTable: PeriodTableEntity | null;
}

function confirmedImport(
  context: Context,
  source: NewTableImportSource,
  startDateRaw: string,
  tableNameRaw: string,
  timeJson: string,
  smartConfigJson: string,
  comboScheduleJson: string,
  maxWeek: number,
  bindPeriodTableId: number | null,
  jwVerified: boolean
): ConfirmedImport {
  const rows: TimeSlotRow[] = parseTimeSlotRows(timeJson);
  let nodes: number = 0;
  for (const r of rows) {
    if (r.node > nodes) { nodes = r.node; }
  }
  if (nodes <= 0) { nodes = Math.max(source.nodesPerDay, 1); }
  const tableName: string = tableNameRaw.trim().length > 0
    ? tableNameRaw.trim()
    : context.resourceManager.getStringByNameSync('default_table_name');
  const table: TimeTableEntity = new TimeTableEntity({
    name: tableName,
    startDate: DateUtils.normalizeStartDate(startDateRaw),
    maxWeek: maxWeek,
    nodesPerDay: nodes,
    timeJson: timeJson,
    color: '#FF6750A4',
    isDefault: false,
    smartConfigJson: smartConfigJson,
    importSourceJson: source.importSourceJson,
    jwSchoolSourceJson: source.jwSchoolSourceJson,
    jwSchoolSourceVerified: jwVerified && source.jwSchoolSourceJson.trim().length > 0,
    periodTableId: bindPeriodTableId
  });
  let periodTable: PeriodTableEntity | null = null;
  if (bindPeriodTableId === null) {
    const parsedPt: ParsedPeriodTable | null = source.periodTable;
    periodTable = new PeriodTableEntity({
      name: parsedPt !== null && parsedPt.name.trim().length > 0 ? parsedPt.name : tableName,
      nodesPerDay: nodes,
      timeJson: timeJson,
      smartConfigJson: smartConfigJson,
      comboScheduleJson: usableComboScheduleJson(timeJson, comboScheduleJson)
    });
  }
  const result: ConfirmedImport = { table: table, periodTable: periodTable };
  return result;
}

/**
 * applyNewTableImport — 建/绑作息表 + 建课表 + 课程复制 + 分组归一 + widget 通知; 返回新表 id。
 * 绑定 id 非空 → 不新建作息表, 表挂共享 id, combo 非空直接拒绝;
 * 未绑定 → 新建私有作息表 (名 = 解析作息名 || 确认表名, nodes = 确认行最大节, combo 经 usable 兜底)。
 */
export async function applyNewTableImport(
  context: Context,
  source: NewTableImportSource,
  confirmedStartDateRaw: string,
  confirmedTableName: string,
  confirmedTimeJson: string,
  confirmedSmartConfigJson: string,
  bindPeriodTableId: number | null,
  fromConfirmedJwImport: boolean = false
): Promise<number> {
  const repo = new ScheduleRepository(await SleepyDatabase.init(context));
  if (bindPeriodTableId !== null && source.comboScheduleJson.trim().length > 0) {
    throw new Error(context.resourceManager.getStringByNameSync('import_combo_needs_new_period_table'));
  }
  let courseMaxEndWeek: number = 0;
  for (const c of source.courses) {
    if (c.endWeek > courseMaxEndWeek) { courseMaxEndWeek = c.endWeek; }
  }
  // 来源没给总周数时保底 20 周, 与教务导入一致
  const maxWeek: number = Math.max(source.maxWeek > 0 ? source.maxWeek : 20, courseMaxEndWeek);
  const confirmed: ConfirmedImport = confirmedImport(context, source, confirmedStartDateRaw, confirmedTableName,
    confirmedTimeJson, confirmedSmartConfigJson, source.comboScheduleJson, maxWeek, bindPeriodTableId,
    fromConfirmedJwImport);
  return await repo.importNewTable(confirmed.table, source.courses, confirmed.periodTable, bindPeriodTableId,
    source.groupIdsAuthoritative);
}

/** 用确认框里的内容覆盖一张课表, 对齐 Android applyTableReplace; 组合作息不带入 */
export async function applyTableReplace(
  context: Context,
  source: NewTableImportSource,
  replaceSource: ReplaceSource,
  targetTableId: number,
  confirmedStartDate: string,
  confirmedTableName: string,
  confirmedTimeJson: string,
  bindPeriodTableId: number | null,
  backupOriginal: boolean
): Promise<void> {
  const repo = new ScheduleRepository(await SleepyDatabase.init(context));
  const target: TimeTableEntity | null = await repo.getTable(targetTableId);
  if (target === null) {
    throw new Error(context.resourceManager.getStringByNameSync('manage_no_table'));
  }
  const confirmed: ConfirmedImport = confirmedImport(context, source, confirmedStartDate, confirmedTableName,
    confirmedTimeJson, '', '', replacedMaxWeek(replaceSource, target.maxWeek), bindPeriodTableId, false);
  await repo.replaceTableWithImport(targetTableId, confirmed.table, source.courses, confirmed.periodTable,
    bindPeriodTableId, source.groupIdsAuthoritative,
    backupOriginal ? context.resourceManager.getStringByNameSync('import_backup_name', target.name) : null);
}

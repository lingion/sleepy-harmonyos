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
  const startDate: string = DateUtils.normalizeStartDate(confirmedStartDateRaw);
  const rows: TimeSlotRow[] = parseTimeSlotRows(confirmedTimeJson);
  let nodes: number = 0;
  for (const r of rows) {
    if (r.node > nodes) { nodes = r.node; }
  }
  if (nodes <= 0) { nodes = Math.max(source.nodesPerDay, 1); }
  let courseMaxEndWeek: number = 0;
  for (const c of source.courses) {
    if (c.endWeek > courseMaxEndWeek) { courseMaxEndWeek = c.endWeek; }
  }
  const tableName = confirmedTableName.trim().length > 0
    ? confirmedTableName.trim()
    : context.resourceManager.getStringByNameSync('default_table_name');
  const table = new TimeTableEntity({
    name: tableName,
    startDate: startDate,
    // 来源没给总周数时保底 20 周, 与教务导入一致
    maxWeek: Math.max(source.maxWeek > 0 ? source.maxWeek : 20, courseMaxEndWeek),
    nodesPerDay: nodes,
    timeJson: confirmedTimeJson,
    color: '#FF6750A4',
    isDefault: false,
    smartConfigJson: confirmedSmartConfigJson,
    importSourceJson: source.importSourceJson,
    jwSchoolSourceJson: source.jwSchoolSourceJson,
    jwSchoolSourceVerified: fromConfirmedJwImport && source.jwSchoolSourceJson.trim().length > 0,
    periodTableId: bindPeriodTableId
  });
  let importedPeriod: PeriodTableEntity | null = null;
  if (bindPeriodTableId !== null) {
    if (source.comboScheduleJson.trim().length > 0) {
      throw new Error(context.resourceManager.getStringByNameSync('import_combo_needs_new_period_table'));
    }
  } else {
    const parsedPt: ParsedPeriodTable | null = source.periodTable;
    const periodName: string = parsedPt !== null && parsedPt.name.trim().length > 0 ? parsedPt.name : tableName;
    importedPeriod = new PeriodTableEntity({
      name: periodName,
      nodesPerDay: rows.length >= 1 ? rows.length : 1,
      timeJson: confirmedTimeJson,
      comboScheduleJson: usableComboScheduleJson(confirmedTimeJson, source.comboScheduleJson)
    });
    importedPeriod.nodesPerDay = nodes;
    importedPeriod.smartConfigJson = confirmedSmartConfigJson;
  }
  return await repo.importNewTable(table, source.courses, importedPeriod, bindPeriodTableId, source.groupIdsAuthoritative);
}
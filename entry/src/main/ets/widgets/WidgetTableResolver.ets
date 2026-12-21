/**
 * WidgetTableResolver — 完整翻译 WidgetTableResolver.kt
 * 策略 (与 App 内选中口径一致, Android resolveCurrentTable 同源):
 * 1. 用户当前选中表 (AppPrefs current_selected_table_id 命中现存表)
 * 2. 否则默认表 (isDefault=true) 且有课
 * 3. 否则任意有课的表 (按课程数最多)
 * 4. 否则 null (widget 显示"请先创建课表")
 */

import { Context } from '@kit.AbilityKit';
import { TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { PeriodTableEntity } from '../model/PeriodTableData';
import { getCurrentTableIdWithoutContext, prefsContextOrNull } from '../utils/AppPrefs';
import { getWidgetTableBinding } from './WidgetBindingPrefs';

const TAG = 'WidgetTableResolver';

export class WidgetTableResolver {
  /**
   * 查找当前要展示的课表。
   * 原 Kotlin: WidgetTableResolver.resolveCurrentTable()
   * date — 水合口径日期 (组合作息按日期取生效 timeJson), 缺省今天,
   * 对齐 Android resolveCurrentTable(date = LocalDate.now(AppClock))。
   */
  static async resolveCurrentTable(date: Date = new Date()): Promise<TimeTableEntity | null> {
    try {
      const db = await WidgetTableResolver.ensureDatabase();
      if (!db) return null;

      const dao = db.timeTableDao;
      if (dao === null) return null;
      const all = await dao.getAll();

      // 当前选中优先 — Android WidgetTableResolver.kt:32-37 selectedHit 同口径
      const currentSelectedId: number | null = getCurrentTableIdWithoutContext();

      let selectedHit: TimeTableEntity | null = null;
      let defaultHit: TimeTableEntity | null = null;
      let best: TimeTableEntity | null = null;
      let bestCount = -1;

      for (const t of all) {
        let count = 0;
        try {
          count = await db.courseDao.countByTable(t.id);
        } catch (e) { console.error('WidgetTableResolver: countByTable failed', e); }
        if (currentSelectedId !== null && t.id === currentSelectedId) {
          selectedHit = t;
        }
        if (t.isDefault && count > 0 && defaultHit === null) {
          defaultHit = t;
        }
        if (count > bestCount) {
          best = t;
          bestCount = count;
        }
      }

      // issue#40 语义: 选中 → 默认(有课) → 有课最多 → null。
      const chosen = selectedHit ?? defaultHit ?? (bestCount > 0 ? best : null);
      // issue#40: 选出的表若绑定了独立时间节次表, 出口水合 —
      // 节次时间/智慧节次/节次数按绑定表解释, 兼容列兜底。悬空引用静默回退旧列。
      return await WidgetTableResolver.hydrate(chosen, date);
    } catch (error) {
      console.error(`${TAG}: resolveCurrentTable failed`, error);
      return null;
    }
  }

  /**
   * 解析指定小组件实例绑定的课表。
   * 未绑定或绑定课表已删除时返回 null，调用方回退全局课表；
   * 删除绑定延迟失效，对齐 Android resolveBoundTable。
   */
  static async resolveBoundTable(context: Context, formId: string, date: Date = new Date()): Promise<TimeTableEntity | null> {
    try {
      const boundId = getWidgetTableBinding(context, formId);
      if (boundId === null) return null;
      const db = await WidgetTableResolver.ensureDatabase(context);
      if (!db) return null;
      const table = await db.timeTableDao.getById(boundId);
      // issue#40: 绑定实例同样按其绑定的独立时间节次表水合 (Android resolveBoundTable 同口径)
      return await WidgetTableResolver.hydrate(table, date);
    } catch (error) {
      console.error(`${TAG}: resolveBoundTable failed`, error);
      return null;
    }
  }

  /** 绑定优先，未绑定回退全局解析。 */
  static async resolveTableForForm(context: Context, formId: string, date: Date = new Date()): Promise<TimeTableEntity | null> {
    const bound = await WidgetTableResolver.resolveBoundTable(context, formId, date);
    if (bound !== null) return bound;
    return await WidgetTableResolver.resolveCurrentTable(date);
  }

  /**
   * 懒初始化数据库单例 — 小组件扩展进程(FormExtensionAbility)与主 App 不是同一进程,
   * 从未有人在这个进程里调用过 SleepyDatabase.init(), 导致 getInstance() 永远拿 null,
   * 不管用户实际有没有课表, 一律回退成"请先创建课表"(issue: 小组件卡片不显示课表)。
   * 显式传入 context 优先(App 内调用方已有 context); 否则兜底 AppPrefs.prefsContextOrNull()
   * (小组件扩展进程走这条路)。两条路都拿不到 context → 返回 null, 调用方按原语义回退。
   */
  private static async ensureDatabase(context?: Context): Promise<SleepyDatabase | null> {
    const existing = SleepyDatabase.getInstance();
    if (existing) return existing;
    const ctx: Context | null = context ?? prefsContextOrNull();
    if (ctx === null) return null;
    try {
      return await SleepyDatabase.init(ctx);
    } catch (error) {
      console.error(`${TAG}: ensureDatabase failed`, error);
      return null;
    }
  }

  /**
   * issue#40 出口水合 — Android TimeTableEntity.hydratedWith(periodTable, date) 同构:
   * nodesPerDay / timeJson(按日期取组合作息生效表) / smartConfigJson 三字段替换。
   * DAO 每次查询产出新实体, 但仍按 Android copy 语义新建对象, 不改入参。
   * periodTableId 为 null / 查无此行 / 读表异常 → 原表 (兼容列兜底)。
   */
  private static async hydrate(table: TimeTableEntity | null, date: Date): Promise<TimeTableEntity | null> {
    if (table === null) return null;
    try {
      const boundId: number | null = table.periodTableId;
      if (boundId === null) return table;
      const db = await WidgetTableResolver.ensureDatabase();
      if (!db) return table;
      const period: PeriodTableEntity | null = await db.periodTableDao.getById(boundId);
      if (period === null) return table;
      const ymd: number = date.getFullYear() * 10000 + (date.getMonth() + 1) * 100 + date.getDate();
      return new TimeTableEntity({
        id: table.id, name: table.name, startDate: table.startDate, maxWeek: table.maxWeek,
        nodesPerDay: period.nodesPerDay, timeJson: period.effectiveTimeJson(ymd),
        color: table.color, isDefault: table.isDefault, smartConfigJson: period.smartConfigJson,
        createdAt: table.createdAt, periodTableId: table.periodTableId,
        preBindSnapshotJson: table.preBindSnapshotJson,
        reminderEnabled: table.reminderEnabled, reminderOverride: table.reminderOverride,
        importSourceJson: table.importSourceJson, jwSchoolSourceJson: table.jwSchoolSourceJson,
        jwSchoolSourceVerified: table.jwSchoolSourceVerified
      });
    } catch (error) {
      console.error(`${TAG}: hydrate failed, fallback to compat columns`, error);
      return table;
    }
  }
}

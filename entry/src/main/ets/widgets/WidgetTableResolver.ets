/**
 * WidgetTableResolver — 完整翻译 WidgetTableResolver.kt
 * 策略 (与 App 内选中口径一致, Android resolveCurrentTable 同源):
 * 1. 用户当前选中表 (AppPrefs current_selected_table_id 命中现存表)
 * 2. 否则默认表 (isDefault=true) 且有课
 * 3. 否则任意有课的表 (按课程数最多)
 * 4. 否则 null (widget 显示"请先创建课表")
 */

import { TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';
import { getCurrentTableIdWithoutContext } from '../utils/AppPrefs';

const TAG = 'WidgetTableResolver';

export class WidgetTableResolver {
  /**
   * 查找当前要展示的课表。
   * 原 Kotlin: WidgetTableResolver.resolveCurrentTable()
   */
  static async resolveCurrentTable(): Promise<TimeTableEntity | null> {
    try {
      const db = SleepyDatabase.getInstance();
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
      // (鸿蒙装载链无 period-table 水合步骤, Android hydratedWith 对应物在
      // 装载方 effectivePeriodTable, 保持原架构不动。)
      const chosen = selectedHit ?? defaultHit ?? (bestCount > 0 ? best : null);
      return chosen;
    } catch (error) {
      console.error(`${TAG}: resolveCurrentTable failed`, error);
      return null;
    }
  }
}
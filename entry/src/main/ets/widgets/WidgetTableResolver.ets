/**
 * WidgetTableResolver — 完整翻译 WidgetTableResolver.kt
 * 策略：
 * 1. 若存在非默认表（用户导入/手动创建的）→ 取有课最多的一个
 * 2. 否则用 default 表
 * 3. 否则返回有课的任意表
 * 4. 否则 null（widget 显示"请先创建课表"）
 */

import { TimeTableEntity } from '../model/ScheduleData';
import { SleepyDatabase } from '../database/SleepyDatabase';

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

      // 优先：用户非默认表且有课的
      let userTableWithCourses: TimeTableEntity | null = null;
      let maxUserCourses = 0;
      for (const t of all) {
        if (t.isDefault) continue;
        try {
          const count = await db.courseDao.countByTable(t.id);
          if (count > 0 && count > maxUserCourses) {
            maxUserCourses = count;
            userTableWithCourses = t;
          }
        } catch (e) { console.error('WidgetTableResolver: countByTable failed (user)', e); }
      }
      if (userTableWithCourses) return userTableWithCourses;

      // 次选：默认表
      const def = await db.timeTableDao.getDefault();
      if (def) {
        try {
          const count = await db.courseDao.countByTable(def.id);
          if (count > 0) return def;
        } catch (e) { console.error('WidgetTableResolver: countByTable failed (default)', e); }
      }

      // 最后：任意有课的表
      let anyWithCourses: TimeTableEntity | null = null;
      let maxAny = 0;
      for (const t of all) {
        try {
          const count = await db.courseDao.countByTable(t.id);
          if (count > 0 && count > maxAny) {
            maxAny = count;
            anyWithCourses = t;
          }
        } catch (error) {
          console.error(`${TAG}: count courses for table ${t.id} failed`, error);
        }
      }
      return anyWithCourses;
    } catch (error) {
      console.error(`${TAG}: resolveCurrentTable failed`, error);
      return null;
    }
  }
}
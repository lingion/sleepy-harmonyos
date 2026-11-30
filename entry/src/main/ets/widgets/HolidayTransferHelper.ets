/**
 * HolidayTransferHelper — 小组件侧共用的按表调休映射查询。
 * 1:1 移植 Android widget/HolidayTransferHelper.kt (全文件, 38L)。
 *
 * 供 widgets/ScheduleWidget.ets 的两日窗口与跳转列取课口径使用:
 * 某表某天实际上谁的课(取课语义, 2026-10-11 报障修复):
 * 补班日 → sourceDate 星期几; 放假日 → null(无课); 未映射=自然星期。
 * tableId 为 0 (鸿蒙端无表/兜底哨兵, 对齐 Android tableId == null 分支)。
 */

import { Context } from '@kit.AbilityKit';
import { fmtTransferDate, HolidayTransferOps } from '../utils/HolidayTransferOps';
import { getHolidayTransfers } from '../utils/AppPrefs';

export class HolidayTransferHelper {
  /**
   * 某表某天实际上谁的课(取课语义, 2026-10-11 报障修复):
   * 补班日 → sourceDate 日期; 放假日 → null(无课); 未映射 = 当天本身。
   * 对齐 Android HolidayTransferHelper.courseDateForDate (:14-19)。
   */
  static courseDateForDate(context: Context, tableId: number, date: Date): string | null {
    const dateKey: string = fmtTransferDate(date);
    if (tableId === 0) {
      return dateKey;
    }
    return HolidayTransferOps.courseDateForDate(dateKey,
      getHolidayTransfers(context, tableId));
  }

  /**
   * 某表某天实际上课的星期几; 放假日 → null(无课); 未映射 = 当天星期。
   * 对齐 Android HolidayTransferHelper.courseDayForDate (:21-25)。
   */
  static courseDayForDate(context: Context, tableId: number, date: Date): number | null {
    const dateKey: string = fmtTransferDate(date);
    if (tableId === 0) {
      const js: number = date.getDay();
      return js === 0 ? 7 : js;
    }
    return HolidayTransferOps.courseDayForDate(dateKey,
      getHolidayTransfers(context, tableId));
  }

  /**
   * 某表某天应"按星期几取课"(正向查遗留语义); 映射命中 → targetDate 的星期几,
   * 未映射=自然星期。遗留列映射兼容方法; 实际取课一律走 courseDateForDate。
   * 对齐 Android HolidayTransferHelper.effectiveDayOfWeek (:33-37)。
   */
  static effectiveDayOfWeek(context: Context, tableId: number, date: Date): number {
    const dateKey: string = fmtTransferDate(date);
    if (tableId === 0) {
      const js: number = date.getDay();
      return js === 0 ? 7 : js;
    }
    return HolidayTransferOps.effectiveDayOfWeek(dateKey,
      getHolidayTransfers(context, tableId));
  }
}

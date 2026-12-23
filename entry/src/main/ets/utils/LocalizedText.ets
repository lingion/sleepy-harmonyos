/**
 * LocalizedText — 拿不到页面 context 的地方按当前语言取文字。
 *
 * 全部同步且不抛错: 小组件、提醒和数据层都能直接调用。
 * 取不到资源(初始化之前、资源缺失)时返回调用方给的可读文字, 不显示空白或键名。
 */

import { Context } from '@kit.AbilityKit';
import { prefsContextOrNull } from './AppPrefs';

export function localizedText(key: string, fallback: string, ...args: (string | number)[]): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) {
    return fallback;
  }
  try {
    const text: string = ctx.resourceManager.getStringByNameSync(key, ...args);
    return text.length > 0 ? text : fallback;
  } catch (e) {
    console.error(`LocalizedText: missing ${key}`, e);
    return fallback;
  }
}

const FALLBACK_DAY_NAMES: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/** 星期名 (1=周一..7=周日), 越界返回空串 */
export function localizedDayName(day: number): string {
  if (day < 1 || day > 7) {
    return '';
  }
  const ctx: Context | null = prefsContextOrNull();
  if (ctx !== null) {
    try {
      const names: string[] = ctx.resourceManager.getStringArrayByNameSync('day_names');
      if (names.length >= 7 && names[day - 1].length > 0) {
        return names[day - 1];
      }
    } catch (e) {
      console.error('LocalizedText: missing day_names', e);
    }
  }
  return FALLBACK_DAY_NAMES[day - 1];
}

/**
 * 两门课共同上课周的文字, 简体与安卓 ConflictDetailReporter.weekText 逐字一致。
 * @param weeks 已拼好的周次, 如 "1-16"、"5"、"1,3,5"
 * @param single 是否只有一周 (部分语言单复数不同)
 * @param parity 1=单周 2=双周 其余=不限
 */
export function commonWeeksText(weeks: string, single: boolean, parity: number): string {
  if (parity === 1) {
    return localizedText('conflict_week_odd', `单周 第${weeks}周`, weeks);
  }
  if (parity === 2) {
    return localizedText('conflict_week_even', `双周 第${weeks}周`, weeks);
  }
  return localizedText(single ? 'conflict_week_single' : 'conflict_week_multi', `第${weeks}周`, weeks);
}

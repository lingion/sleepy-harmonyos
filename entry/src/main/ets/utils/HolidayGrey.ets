/**
 * HolidayGrey — 节假日灰显的渲染门面
 *
 * 对齐 Android 的三段链路:
 *   util/AppPrefs.kt:958-996                 四个开关的读写与默认值
 *   util/HolidayManager.kt:122/339           decideGrey / fastComputeGreyDays 判定
 *   ui/component/CourseTableView.kt:1752-1755 灰显的视觉落地(底色降 alpha + 文字删除线)
 *
 * 本文件只做「门面」, 不重复实现判定逻辑:
 *   - 判定核在 utils/HolidayRules.ets (shouldGreyDate / greyDaysForWeek)
 *   - 开关读写在 utils/AppPrefs.ets (isHolidayGreyHoliday 等)
 *   - 本文件负责把两者接起来, 并提供渲染层直接可用的样式原语
 *
 * 渲染层怎么用(课表视图 CourseTableView 的接法见本文件底部注释):
 *   1. greyDays = HolidayGrey.greyDaysForTableWeek(context, startDate, week)
 *      → 得到本周要置灰的星期几集合 (1..7)
 *   2. 课程落在 greyDays 里 → 底色与文字色走 HolidayGrey.withAlpha(色, 0.6)
 *   3. 灰显样式为 strikethrough → 文字加 .decoration({ type: TextDecorationType.LineThrough })
 *
 * 与 Android 的差异(必须让调用方知晓):
 *   - Android 的「放假日 → 补班日」调课映射(issue#44 的永不灰豁免)在鸿蒙端没有数据源,
 *     所以鸿蒙端不实现该豁免。详见 utils/HolidayRules.ets 灰显段的头注释。
 */

import { Context } from '@kit.AbilityKit';
import {
  HolidayGreyOptions,
  HolidayOverrideEntry,
  greyDaysForWeek,
  readHolidayOverrides,
  shouldGreyDate
} from './HolidayRules';
import {
  HOLIDAY_STYLE_STRIKETHROUGH,
  getHolidayStyle,
  isHolidayIgnoreWorkday,
  isHolidayGreyHoliday,
  isHolidayGreyWeekend
} from './AppPrefs';

/**
 * 灰显的不透明度 — 对齐 Android SleepyTheme.Alpha.inactive = 0.6f
 * (Android 出处: ui/theme/Theme.kt:395)。
 */
export const GREY_ALPHA: number = 0.6;

/**
 * 读当前三个开关 — 对齐 Android fastComputeGreyDays 开头的三次 AppPrefs 读取
 * (HolidayManager.kt:128-133)。
 */
export function holidayGreyOptions(context: Context): HolidayGreyOptions {
  return new HolidayGreyOptions(
    isHolidayGreyHoliday(context),
    isHolidayGreyWeekend(context),
    isHolidayIgnoreWorkday(context));
}

/**
 * 读用户覆盖段 — 覆盖段是用户自己写进 KEY_HOLIDAY_OVERRIDES 的自定义节假日/补班日区间。
 * 与 Android AppPrefs.getHolidayRanges(ctx) 同义。
 */
export function holidayOverrides(context: Context): HolidayOverrideEntry[] {
  return readHolidayOverrides(context);
}

/**
 * 某课表某周里要置灰的星期几 — 对齐 Android SchedulePresentationCache.weekGreyDays
 * (SchedulePresentationCache.kt:112) 的返回值语义。
 *
 * @param context 页面 context
 * @param startDate 课表起始日期 "yyyy-MM-dd"
 * @param week 周次, 1 起
 * @returns 星期几集合 (1=周一 ... 7=周日); 空集 = 本周不灰
 */
export function greyDaysForTableWeek(
  context: Context,
  startDate: string,
  week: number
): Set<number> {
  const options: HolidayGreyOptions = holidayGreyOptions(context);
  if (!options.greyHoliday && !options.greyWeekend) {
    return new Set<number>();
  }
  return greyDaysForWeek(startDate, week, holidayOverrides(context), options);
}

/**
 * 某一天是否置灰 — 对齐 Android HolidayManager.shouldGrey(ctx, date, tableId)
 * (HolidayManager.kt:168) 的单日用法, 小组件按具体日期判定时用这个。
 */
export function isGreyDate(context: Context, date: Date): boolean {
  const options: HolidayGreyOptions = holidayGreyOptions(context);
  return shouldGreyDate(date, holidayOverrides(context), options);
}

/**
 * 当前灰显样式 — 对齐 Android AppPrefs.getHolidayStyle(ctx)。
 */
export function holidayStyle(context: Context): string {
  return getHolidayStyle(context);
}

/**
 * 当前是否走删除线样式 — 对齐 Android CourseTableView.kt:1755 的
 * "isGrey && effectiveHolidayStyle == "strikethrough"" 判定。
 */
export function isStrikethroughStyle(context: Context): boolean {
  return getHolidayStyle(context) === HOLIDAY_STYLE_STRIKETHROUGH;
}

/**
 * 给颜色加 alpha — 对齐 Android 的 Color.copy(alpha = ...) 语义。
 *
 * Android 的灰显落地是:
 *   val effectiveBg = if (isGrey) bg.copy(alpha = SleepyTheme.Alpha.inactive) else bg
 *   val effectiveFg = if (isGrey) fg.copy(alpha = SleepyTheme.Alpha.inactive) else fg
 * (CourseTableView.kt:1752-1753)
 *
 * ArkUI 的颜色字符串格式是 #AARRGGBB(alpha 在前), 本函数把 alpha 写进首位。
 * 支持两种输入:
 *   - 8 位 '#AARRGGBB' → 保留 RGB, 替换 alpha
 *   - 6 位 '#RRGGBB'   → 按不透明原色处理, 只写 alpha
 *
 * @param hex 原色
 * @param alpha 不透明度, 0..1
 * @return '#AARRGGBB'
 */
export function withAlpha(hex: string, alpha: number): string {
  if (hex.length === 0) return hex;
  const body: string = hex.startsWith('#') ? hex.substring(1) : hex;
  let rgb: string = body;
  if (body.length === 8) {
    rgb = body.substring(2);
  } else if (body.length !== 6) {
    // 认不出的颜色原样返回, 不猜
    return hex;
  }
  const a: number = Math.round(Math.max(0, Math.min(1, alpha)) * 255);
  return `#${a.toString(16).padStart(2, '0')}${rgb}`;
}

/**
 * 灰显后的底色 — 渲染层直接用这个取课程卡底色。
 */
export function greyedBackground(hex: string, isGrey: boolean): string {
  return isGrey ? withAlpha(hex, GREY_ALPHA) : hex;
}

/**
 * 灰显后的文字色 — 渲染层直接用这个取课程卡文字色。
 */
export function greyedForeground(hex: string, isGrey: boolean): string {
  return isGrey ? withAlpha(hex, GREY_ALPHA) : hex;
}

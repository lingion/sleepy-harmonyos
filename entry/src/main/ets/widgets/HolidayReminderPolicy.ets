/**
 * HolidayReminderPolicy — 节假日提醒策略
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/util/HolidayReminderPolicy.kt   (纯策略)
 *   app/src/main/java/com/lingion/sleepy/util/HolidayReminderPolicyAdapter.kt (取数 + 开关装配)
 *
 * Android 的节假日数据来自联网 API (holiday-calendar/data/CN/{year}.json),
 * 鸿蒙端没有这套联网数据源, 本文件改用"本地静态规则表":
 *   - 固定公历节日: 元旦 01-01, 劳动节 05-01, 国庆节 10-01 (法定三天/七天范围按规则表给出)
 *   - 清明节: 04-04 或 04-05
 *   - 春节: 农历正月初一, 用一张 2024-2030 的公历对照表换算
 *   - 用户覆盖段: 复用 AppPrefs.KEY_HOLIDAY_OVERRIDES(JSON), 格式与 Android
 *     HolidayRangeOps.encodeOverrides 一致(type: public_holiday / transfer_workday / removed)
 *
 * 与 Android 的差异:
 *   - 数据来源是静态表, 不是联网数据; 未覆盖的年份视为 DATA_UNAVAILABLE(放行提醒),
 *     与 Android "当年数据拉取失败" 的兜底语义一致
 *   - Android 的"调休放假日 → 补班日"映射(用户手选)在鸿蒙端没有数据来源,
 *     TRANSFER_HOLIDAY 分类保留但当前无数据会命中; MAKEUP_WORKDAY 依赖
 *     transfer_workday 类型的覆盖段
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import {
  KEY_HOLIDAY_REMINDER_RULES_ENABLED,
  KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY,
  KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY,
  KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY,
  KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND,
  KEY_HOLIDAY_OVERRIDES
} from '../utils/AppPrefs';

const PREF_FILE: string = 'sleepy_prefs';

/** 节假日分类 — 对齐 Android HolidayReminderPolicy.Category */
export enum HolidayCategory {
  NORMAL_WEEKDAY = 0,
  PUBLIC_HOLIDAY = 1,
  TRANSFER_HOLIDAY = 2,
  MAKEUP_WORKDAY = 3,
  ORDINARY_WEEKEND = 4,
  DATA_UNAVAILABLE = 5
}

/** 判定结果 — 对齐 Android HolidayReminderPolicy.Result */
export class HolidayDecision {
  category: HolidayCategory = HolidayCategory.NORMAL_WEEKDAY;
  allowReminder: boolean = true;
}

/** 一条节假日区间(用户覆盖段) */
export class HolidayRangeEntry {
  id: string = '';
  name: string = '';
  /** "yyyy-MM-dd" */
  start: string = '';
  /** "yyyy-MM-dd" */
  end: string = '';
  /** public_holiday / transfer_workday / removed */
  type: string = '';
  sourceKey: string = '';
}

export class HolidayReminderPolicy {
  // ── 静态规则表 ──────────────────────────────────────────────

  /**
   * 固定公历节日区间(闭区间)。
   * 每项: 名称, 月, 日, 持续天数。
   */
  private static readonly FIXED_RANGES: string[][] = [
    ['元旦', '1', '1', '1'],
    ['劳动节', '5', '1', '5'],
    ['国庆节', '10', '1', '7'],
  ];

  /** 清明节: 04-04 或 04-05 */
  private static readonly QINGMING: number[][] = [
    [4, 4],
    [4, 5]
  ];

  /**
   * 春节(农历正月初一) 公历对照表 2024-2030。
   * 每年持续 7 天(除夕至初六)。
   */
  private static readonly SPRING_FESTIVAL: number[][] = [
    [2024, 2, 10],
    [2025, 1, 29],
    [2026, 2, 17],
    [2027, 2, 6],
    [2028, 1, 26],
    [2029, 2, 13],
    [2030, 2, 3]
  ];

  private static readonly SPRING_FESTIVAL_DAYS: number = 7;

  // ── 策略判定 ────────────────────────────────────────────────

  /**
   * 纯判定 — 对齐 Android HolidayReminderPolicy.decide。
   *
   * @param date 目标日期
   * @param publicHolidays 法定节假日集合(内部用 "yyyy-MM-dd" 字符串)
   * @param transferWorkdays 补班日集合
   * @param transferSources 调休放假日集合(命中即为 TRANSFER_HOLIDAY)
   * @param rulesEnabled 节假日提醒规则总开关
   * @param publicHolidayReminder 法定节假日是否提醒
   * @param transferHolidayReminder 调休放假日是否提醒
   * @param makeupWorkdayReminder 补班日是否提醒
   * @param ordinaryWeekendReminder 普通周末是否提醒
   * @param dataAvailable 当年节假日数据是否可用
   */
  static decide(
    date: Date,
    publicHolidays: Set<string>,
    transferWorkdays: Set<string>,
    transferSources: Set<string>,
    rulesEnabled: boolean,
    publicHolidayReminder: boolean,
    transferHolidayReminder: boolean,
    makeupWorkdayReminder: boolean,
    ordinaryWeekendReminder: boolean,
    dataAvailable: boolean
  ): HolidayDecision {
    const result = new HolidayDecision();
    if (!rulesEnabled) {
      result.category = HolidayReminderPolicy.classify(date, publicHolidays, transferWorkdays, transferSources);
      result.allowReminder = true;
      return result;
    }
    if (!dataAvailable) {
      result.category = HolidayCategory.DATA_UNAVAILABLE;
      result.allowReminder = true;
      return result;
    }
    const category: HolidayCategory = HolidayReminderPolicy.classify(
      date, publicHolidays, transferWorkdays, transferSources);
    result.category = category;
    switch (category) {
      case HolidayCategory.NORMAL_WEEKDAY:
        result.allowReminder = true;
        break;
      case HolidayCategory.PUBLIC_HOLIDAY:
        result.allowReminder = publicHolidayReminder;
        break;
      case HolidayCategory.TRANSFER_HOLIDAY:
        result.allowReminder = transferHolidayReminder;
        break;
      case HolidayCategory.MAKEUP_WORKDAY:
        result.allowReminder = makeupWorkdayReminder;
        break;
      case HolidayCategory.ORDINARY_WEEKEND:
        result.allowReminder = ordinaryWeekendReminder;
        break;
      default:
        result.allowReminder = true;
        break;
    }
    return result;
  }

  /** 分类 — 对齐 Android HolidayReminderPolicy.classify */
  private static classify(
    date: Date,
    publicHolidays: Set<string>,
    transferWorkdays: Set<string>,
    transferSources: Set<string>
  ): HolidayCategory {
    const key: string = HolidayReminderPolicy.formatDate(date);
    if (transferWorkdays.has(key)) return HolidayCategory.MAKEUP_WORKDAY;
    if (publicHolidays.has(key) && transferSources.has(key)) return HolidayCategory.TRANSFER_HOLIDAY;
    if (publicHolidays.has(key)) return HolidayCategory.PUBLIC_HOLIDAY;
    const dow: number = date.getDay() === 0 ? 7 : date.getDay();
    if (dow >= 6) return HolidayCategory.ORDINARY_WEEKEND;
    return HolidayCategory.NORMAL_WEEKDAY;
  }

  // ── 静态规则取数 ────────────────────────────────────────────

  /** "yyyy-MM-dd" */
  static formatDate(date: Date): string {
    const y: number = date.getFullYear();
    const m: string = String(date.getMonth() + 1).padStart(2, '0');
    const d: string = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  /**
   * 某年的法定节假日集合(静态表 + 用户覆盖段)。
   * 返回的 Set 里是 "yyyy-MM-dd" 字符串。
   */
  static publicHolidaysForYear(year: number, overrides: HolidayRangeEntry[]): Set<string> {
    const set: Set<string> = new Set<string>();
    for (const range of HolidayReminderPolicy.FIXED_RANGES) {
      const month: number = Number(range[1]);
      const day: number = Number(range[2]);
      const days: number = Number(range[3]);
      for (let i = 0; i < days; i++) {
        const d: Date = new Date(year, month - 1, day + i);
        set.add(HolidayReminderPolicy.formatDate(d));
      }
    }
    for (const q of HolidayReminderPolicy.QINGMING) {
      const d: Date = new Date(year, q[0] - 1, q[1]);
      set.add(HolidayReminderPolicy.formatDate(d));
    }
    for (const s of HolidayReminderPolicy.SPRING_FESTIVAL) {
      if (s[0] !== year) continue;
      const start: Date = new Date(s[0], s[1] - 1, s[2]);
      for (let i = 0; i < HolidayReminderPolicy.SPRING_FESTIVAL_DAYS; i++) {
        const d: Date = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i);
        set.add(HolidayReminderPolicy.formatDate(d));
      }
    }
    // 用户覆盖段
    for (const ov of overrides) {
      if (ov.type === 'transfer_workday' || ov.type === 'removed') continue;
      HolidayReminderPolicy.expandRange(ov.start, ov.end, set);
    }
    return set;
  }

  /** 某年的补班日集合(静态表没有, 只能来自用户覆盖段) */
  static transferWorkdaysForYear(year: number, overrides: HolidayRangeEntry[]): Set<string> {
    const set: Set<string> = new Set<string>();
    for (const ov of overrides) {
      if (ov.type !== 'transfer_workday') continue;
      HolidayReminderPolicy.expandRange(ov.start, ov.end, set);
    }
    return set;
  }

  /** 静态表是否覆盖该年(春节表只到 2030) */
  static dataAvailableForYear(year: number): boolean {
    for (const s of HolidayReminderPolicy.SPRING_FESTIVAL) {
      if (s[0] === year) return true;
    }
    return false;
  }

  private static expandRange(start: string, end: string, into: Set<string>): void {
    if (start === '' || end === '') return;
    const s: Date = HolidayReminderPolicy.parseDate(start);
    const e: Date = HolidayReminderPolicy.parseDate(end);
    if (isNaN(s.getTime()) || isNaN(e.getTime())) return;
    const cur: Date = new Date(s.getFullYear(), s.getMonth(), s.getDate());
    const last: Date = new Date(e.getFullYear(), e.getMonth(), e.getDate());
    if (cur.getTime() > last.getTime()) return;
    while (cur.getTime() <= last.getTime()) {
      into.add(HolidayReminderPolicy.formatDate(cur));
      cur.setDate(cur.getDate() + 1);
    }
  }

  private static parseDate(str: string): Date {
    const parts: string[] = str.split('-');
    const y: number = Number(parts[0]);
    const m: number = Number(parts[1]);
    const d: number = Number(parts[2]);
    if (isNaN(y) || isNaN(m) || isNaN(d)) return new Date(NaN);
    return new Date(y, m - 1, d);
  }

  // ── 覆盖段编解码(与 Android HolidayRangeOps 一致) ───────────

  static decodeOverrides(json: string): HolidayRangeEntry[] {
    const result: HolidayRangeEntry[] = [];
    if (json === '') return result;
    let arr: Object[] = [];
    try {
      arr = JSON.parse(json) as Object[];
    } catch (e) {
      console.error('HolidayReminderPolicy: decodeOverrides parse failed', e);
      return result;
    }
    for (const item of arr) {
      const obj: Record<string, Object> = item as Record<string, Object>;
      const id: string = (obj['id'] as string) || '';
      const type: string = (obj['type'] as string) || '';
      const start: string = (obj['start'] as string) || '';
      const end: string = (obj['end'] as string) || '';
      if (id === '' || start === '' || end === '') continue;
      if (type !== 'public_holiday' && type !== 'transfer_workday' && type !== 'removed') continue;
      const entry = new HolidayRangeEntry();
      entry.id = id;
      entry.name = (obj['name'] as string) || '';
      entry.start = start;
      entry.end = end;
      entry.type = type;
      entry.sourceKey = (obj['sourceKey'] as string) || '';
      result.push(entry);
    }
    return result;
  }

  // ── 上下文装配(对应 Android HolidayReminderPolicyAdapter) ────

  /**
   * 取某日期的节假日提醒判定结果。
   * 与 Android decide(ctx, date, tableId) 等价(tableId 在鸿蒙端无对应语义, 忽略)。
   */
  static decideForDate(context: Context, date: Date): HolidayDecision {
    const year: number = date.getFullYear();
    const overrides: HolidayRangeEntry[] = HolidayReminderPolicy.readOverrides(context);
    const holidays: Set<string> = HolidayReminderPolicy.publicHolidaysForYear(year, overrides);
    const workdays: Set<string> = HolidayReminderPolicy.transferWorkdaysForYear(year, overrides);
    // 鸿蒙端没有"放假日 → 补班日"映射数据源, 故 transferSources 恒为空
    const transferSources: Set<string> = new Set<string>();

    const rulesEnabled: boolean = HolidayReminderPolicy.readBool(
      context, KEY_HOLIDAY_REMINDER_RULES_ENABLED, false);
    const publicHolidayReminder: boolean = HolidayReminderPolicy.readBool(
      context, KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY, true);
    const transferHolidayReminder: boolean = HolidayReminderPolicy.readBool(
      context, KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY, true);
    const makeupWorkdayReminder: boolean = HolidayReminderPolicy.readBool(
      context, KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY, true);
    const ordinaryWeekendReminder: boolean = HolidayReminderPolicy.readBool(
      context, KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND, true);
    const dataAvailable: boolean = HolidayReminderPolicy.dataAvailableForYear(year);

    return HolidayReminderPolicy.decide(
      date, holidays, workdays, transferSources,
      rulesEnabled, publicHolidayReminder, transferHolidayReminder,
      makeupWorkdayReminder, ordinaryWeekendReminder, dataAvailable);
  }

  /** 该日期是否允许提醒 — 供调度器直接使用 */
  static allowsReminder(context: Context, date: Date): boolean {
    try {
      return HolidayReminderPolicy.decideForDate(context, date).allowReminder;
    } catch (e) {
      console.error('HolidayReminderPolicy: allowsReminder failed', e);
      return true;
    }
  }

  private static readOverrides(context: Context): HolidayRangeEntry[] {
    const raw: string = HolidayReminderPolicy.readString(context, KEY_HOLIDAY_OVERRIDES, '[]');
    return HolidayReminderPolicy.decodeOverrides(raw);
  }

  private static readBool(context: Context, key: string, fallback: boolean): boolean {
    try {
      const prefs: preferences.Preferences | undefined =
        preferences.getPreferencesSync(context, { name: PREF_FILE });
      if (!prefs) return fallback;
      const value: preferences.ValueType = prefs.getSync(key, fallback);
      return value === null || value === undefined ? fallback : (value as boolean);
    } catch (e) {
      console.error('HolidayReminderPolicy: readBool failed', e);
      return fallback;
    }
  }

  private static readString(context: Context, key: string, fallback: string): string {
    try {
      const prefs: preferences.Preferences | undefined =
        preferences.getPreferencesSync(context, { name: PREF_FILE });
      if (!prefs) return fallback;
      const value: preferences.ValueType = prefs.getSync(key, fallback);
      if (value === null || value === undefined) return fallback;
      return (value as string) || fallback;
    } catch (e) {
      console.error('HolidayReminderPolicy: readString failed', e);
      return fallback;
    }
  }
}

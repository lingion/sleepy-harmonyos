/**
 * HolidayReminderPolicy — 节假日提醒策略
 *
 * 移植自 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/util/HolidayReminderPolicy.kt   (纯策略)
 *   app/src/main/java/com/lingion/sleepy/util/HolidayReminderPolicyAdapter.kt (取数 + 开关装配)
 *   app/src/main/java/com/lingion/harmonyos 侧新增 utils/HolidayManager.ets (联网年数据)
 *
 * 数据面(对齐 Android #143 数据完整性口径):
 *   联网年数据(holiday-calendar API, 端午/中秋/调休补班日全集) + 用户覆盖段(KEY_HOLIDAY_OVERRIDES)
 *   + 该表调休映射(getHolidayTransfers → 调休放假日子规则的数据源)。
 *   静态规则表已退役 — 静态表缺端午/中秋且 2031 起整年放行, Android 同样没有静态表。
 *
 * 与 Android 的差异(平台现实, 如实记档):
 *   - Android decide 链路全 suspend; 本端判定入口是同步函数(被 CourseReminderWindow/
 *     ClassDndScheduler 的同步闭包消费), 取数拆两级: async 入口先 await
 *     HolidayManager.ensureYearLoaded 预热, 同步判定只读缓存(内存+磁盘),
 *     预热后与 Android getYearData 后的取值同值。
 *   - dataAvailable 语义同 Android yearData.available: 有缓存即权威; 无缓存且未失败
 *     (如从未拉过网络)→ 放行提醒。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import {
  KEY_HOLIDAY_REMINDER_RULES_ENABLED,
  KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY,
  KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY,
  KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY,
  KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND,
  KEY_HOLIDAY_OVERRIDES,
  getHolidayTransfers
} from '../utils/AppPrefs';
import {
  TYPE_PUBLIC_HOLIDAY, TYPE_TRANSFER_WORKDAY,
  peekYearEntries, yearDataAvailable
} from '../utils/HolidayManager';
import { persistPrefs, PrefsMirror } from '../utils/PrefsMirror';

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
  // ── 策略判定 ────────────────────────────────────────────────

  /**
   * 纯判定 — 对齐 Android HolidayReminderPolicy.decide。
   *
   * @param date 目标日期
   * @param publicHolidays 法定节假日集合("yyyy-MM-dd")
   * @param transferWorkdays 补班日集合
   * @param transferSources 调休放假日集合(该表调休映射的 sourceDate, 命中即为 TRANSFER_HOLIDAY)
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
      case HolidayCategory.PUBLIC_HOLIDAY: result.allowReminder = publicHolidayReminder; break;
      case HolidayCategory.TRANSFER_HOLIDAY: result.allowReminder = transferHolidayReminder; break;
      case HolidayCategory.MAKEUP_WORKDAY: result.allowReminder = makeupWorkdayReminder; break;
      case HolidayCategory.ORDINARY_WEEKEND: result.allowReminder = ordinaryWeekendReminder; break;
      default: result.allowReminder = true; break;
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

  // ── 网络数据 + 覆盖段 → 集合 ────────────────────────────────

  /**
   * 网络条目 + 用户覆盖段 → 当年(法定节假日, 补班日)集合。
   * removed 覆盖段按日期段删除(与 utils/HolidayRules.resolvePublicHolidays 同一口径);
   * public_holiday / transfer_workday 覆盖段整段加入 — 对齐 Android HolidayRangeOps
   * mergeSegments(toSets) 的生效集合结果。
   */
  private static effectiveSets(
    context: Context,
    year: number,
    overrides: HolidayRangeEntry[]
  ): [Set<string>, Set<string>] {
    const holidays: Set<string> = new Set<string>();
    const workdays: Set<string> = new Set<string>();
    for (const entry of peekYearEntries(context, year)) {
      if (entry.type === TYPE_PUBLIC_HOLIDAY) holidays.add(entry.date);
      else if (entry.type === TYPE_TRANSFER_WORKDAY) workdays.add(entry.date);
    }
    for (const ov of overrides) {
      if (ov.type !== 'removed') continue;
      HolidayReminderPolicy.expandRange(ov.start, ov.end, holidays, true);
      HolidayReminderPolicy.expandRange(ov.start, ov.end, workdays, true);
    }
    for (const ov of overrides) {
      if (ov.type === 'public_holiday') {
        HolidayReminderPolicy.expandRange(ov.start, ov.end, holidays, false);
      } else if (ov.type === 'transfer_workday') {
        HolidayReminderPolicy.expandRange(ov.start, ov.end, workdays, false);
      }
    }
    return [holidays, workdays];
  }

  // ── 覆盖段与调休映射的读取 ──────────────────────────────────

  /** "yyyy-MM-dd" */
  static formatDate(date: Date): string {
    const y: number = date.getFullYear();
    const m: string = String(date.getMonth() + 1).padStart(2, '0');
    const d: string = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }

  private static expandRange(start: string, end: string, into: Set<string>, remove: boolean): void {
    if (start === '' || end === '') return;
    const s: Date = HolidayReminderPolicy.parseDate(start);
    const e: Date = HolidayReminderPolicy.parseDate(end);
    if (isNaN(s.getTime()) || isNaN(e.getTime())) return;
    const cur: Date = new Date(s.getFullYear(), s.getMonth(), s.getDate());
    const last: Date = new Date(e.getFullYear(), e.getMonth(), e.getDate());
    if (cur.getTime() > last.getTime()) return;
    while (cur.getTime() <= last.getTime()) {
      if (remove) into.delete(HolidayReminderPolicy.formatDate(cur));
      else into.add(HolidayReminderPolicy.formatDate(cur));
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
   * 取某日期的节假日提醒判定结果 — 对齐 Android HolidayReminderPolicyAdapter.decide(ctx, date, tableId)。
   *
   * @param tableId 所属课表(调休放假日子规则按表读该表的调休映射); 缺省 = 不带映射数据源
   */
  static decideForDate(context: Context, date: Date, tableId?: number): HolidayDecision {
    const year: number = date.getFullYear();
    const overrides: HolidayRangeEntry[] = HolidayReminderPolicy.readOverrides(context);
    const sets: [Set<string>, Set<string>] = HolidayReminderPolicy.effectiveSets(context, year, overrides);
    const holidays: Set<string> = sets[0];
    const workdays: Set<string> = sets[1];
    // 调休放假日数据源 = 该表调休映射的放假日(sourceDate) — 对齐 Android adapter
    // transfers = AppPrefs.getHolidayTransfers(ctx, tableId) 后 classify 的 sourceDate 命中。
    const transferSources: Set<string> = new Set<string>();
    if (tableId !== undefined && tableId >= 0) {
      for (const t of getHolidayTransfers(context, tableId)) {
        transferSources.add(t.sourceDate);
      }
    }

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
    const dataAvailable: boolean = yearDataAvailable(context, year);

    return HolidayReminderPolicy.decide(
      date, holidays, workdays, transferSources,
      rulesEnabled, publicHolidayReminder, transferHolidayReminder,
      makeupWorkdayReminder, ordinaryWeekendReminder, dataAvailable);
  }

  /** 该日期是否允许提醒 — 供调度器直接使用 */
  static allowsReminder(context: Context, date: Date, tableId?: number): boolean {
    try {
      return HolidayReminderPolicy.decideForDate(context, date, tableId).allowReminder;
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
      const value: preferences.ValueType = PrefsMirror.resolve<boolean>(PREF_FILE, key,
        prefs.getSync(key, fallback) as boolean, fallback);
      return value === null || value === undefined ? fallback : (value as boolean);
    } catch (e) {
      console.error('HolidayReminderPolicy: readBool failed', e);
      return fallback;
    }
  }

  static isRulesEnabled(context: Context): boolean {
    return HolidayReminderPolicy.readBool(context, KEY_HOLIDAY_REMINDER_RULES_ENABLED, false);
  }

  static isPublicHolidayEnabled(context: Context): boolean {
    return HolidayReminderPolicy.readBool(context, KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY, true);
  }

  static isTransferHolidayEnabled(context: Context): boolean {
    return HolidayReminderPolicy.readBool(context, KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY, true);
  }

  static isMakeupWorkdayEnabled(context: Context): boolean {
    return HolidayReminderPolicy.readBool(context, KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY, true);
  }

  static isOrdinaryWeekendEnabled(context: Context): boolean {
    return HolidayReminderPolicy.readBool(context, KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND, true);
  }

  private static writeBool(context: Context, key: string, value: boolean): void {
    PrefsMirror.set(PREF_FILE, key, value);
    const prefs: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: PREF_FILE });
    if (!prefs) return;
    prefs.putSync(key, value);
    persistPrefs(prefs, 'HolidayReminderPolicy');
  }

  static setRulesEnabled(context: Context, value: boolean): void {
    HolidayReminderPolicy.writeBool(context, KEY_HOLIDAY_REMINDER_RULES_ENABLED, value);
  }

  static setPublicHolidayEnabled(context: Context, value: boolean): void {
    HolidayReminderPolicy.writeBool(context, KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY, value);
  }

  static setTransferHolidayEnabled(context: Context, value: boolean): void {
    HolidayReminderPolicy.writeBool(context, KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY, value);
  }

  static setMakeupWorkdayEnabled(context: Context, value: boolean): void {
    HolidayReminderPolicy.writeBool(context, KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY, value);
  }

  static setOrdinaryWeekendEnabled(context: Context, value: boolean): void {
    HolidayReminderPolicy.writeBool(context, KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND, value);
  }

  private static readString(context: Context, key: string, fallback: string): string {
    try {
      const prefs: preferences.Preferences | undefined =
        preferences.getPreferencesSync(context, { name: PREF_FILE });
      if (!prefs) return fallback;
      const value: preferences.ValueType = PrefsMirror.resolve<string>(PREF_FILE, key,
        prefs.getSync(key, fallback) as string, fallback);
      if (value === null || value === undefined) return fallback;
      return (value as string) || fallback;
    } catch (e) {
      console.error('HolidayReminderPolicy: readString failed', e);
      return fallback;
    }
  }
}

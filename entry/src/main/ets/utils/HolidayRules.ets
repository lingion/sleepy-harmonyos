/**
 * HolidayRules — 静态节假日规则表与判定函数
 *
 * 数据源与 Android 端一致的上游 holiday-calendar(CN), 静态内置 2024-2027 四年,
 * 每个条目类型与 Android HolidayManager 一致:
 *   - public_holiday  法定节假日(放假)
 *   - transfer_workday 调休补班日(周末上班)
 *
 * 与 Android 的差异(必须让调用方知晓):
 *   - Android 联网按年拉取, 本表只覆盖 2024-2027; 超出范围按 DATA_UNAVAILABLE 处理
 *     (与 Android "当年数据拉取失败" 的兜底语义一致: 放行提醒, 不误伤用户)
 *   - Android 有"放假日 → 补班日"的显式映射数据源(用户手选), 本表没有该数据,
 *     改用可从静态表直接推导的规则: 落在周六/周日的法定节假日 → 调休放假日
 *     (TRANSFER_HOLIDAY), 其余法定节假日 → 法定节假日(PUBLIC_HOLIDAY)
 *
 * 用户覆盖段(KEY_HOLIDAY_OVERRIDES)在本模块里可显式传入, 覆盖格式与 Android
 * HolidayRangeOps.encodeOverrides 一致:
 *   { id, name, start, end, type, sourceKey }
 *   type ∈ public_holiday / transfer_workday / removed
 *
 * 提醒调度侧(reminder 子代理)请直接消费本文件导出的判定函数, 不要重复实现静态表。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { AppPrefs } from './AppPrefs';
import { HolidayTransferEntry } from './WeekDisplayResolver';
import { persistPrefs, PrefsMirror } from './PrefsMirror';

/**
 * 资源化取串兜底 — Context 未就绪或读取失败时返回空串, 不内置中文兜底字面量。
 */
function resLabel(name: string): string {
  try {
    return AppPrefs.ctx().resourceManager.getStringByNameSync(name);
  } catch (e) {
    return '';
  }
}

/** 节假日分类 — 与 widgets/HolidayReminderPolicy.HolidayCategory 数值对齐 */
export enum HolidayDateKind {
  NORMAL_WEEKDAY = 0,
  PUBLIC_HOLIDAY = 1,
  TRANSFER_HOLIDAY = 2,
  MAKEUP_WORKDAY = 3,
  ORDINARY_WEEKEND = 4,
  DATA_UNAVAILABLE = 5
}

/** 静态表里的一个条目 */
export class HolidayRuleEntry {
  /** "yyyy-MM-dd" */
  date: string = '';
  /** 节日名, 如 "春节" / "春节补班" */
  name: string = '';
  /** 该条目属于哪一类 */
  kind: HolidayDateKind = HolidayDateKind.PUBLIC_HOLIDAY;

  constructor(date: string = '', name: string = '', kind: HolidayDateKind = HolidayDateKind.PUBLIC_HOLIDAY) {
    this.date = date;
    this.name = name;
    this.kind = kind;
  }
}

/** 用户覆盖段 */
export class HolidayOverrideEntry {
  id: string = '';
  name: string = '';
  /** "yyyy-MM-dd" */
  start: string = '';
  /** "yyyy-MM-dd" */
  end: string = '';
  /** public_holiday / transfer_workday / removed */
  type: string = '';
  sourceKey: string = '';

  constructor(id: string = '', name: string = '', start: string = '', end: string = '', type: string = '') {
    this.id = id;
    this.name = name;
    this.start = start;
    this.end = end;
    this.type = type;
  }
}

/** 静态表覆盖的年份 */
export const HOLIDAY_RULE_YEARS: number[] = [2024, 2025, 2026, 2027];

/** 覆盖段类型常量 */
export const HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY: string = 'public_holiday';
export const HOLIDAY_OVERRIDE_TRANSFER_WORKDAY: string = 'transfer_workday';
export const HOLIDAY_OVERRIDE_REMOVED: string = 'removed';

/**
 * 静态表原始数据: [年份, 法定节假日(date:name|...), 调休补班日(date:name|...)]
 * 数据来自 holiday-calendar(CN) 2024-2027, 类型字段与 Android 完全一致。
 */
const RAW_TABLE: string[][] = [
  [
    '2024',
    '2024-01-01:元旦|2024-02-10:春节|2024-02-11:春节|2024-02-12:春节|2024-02-13:春节|2024-02-14:春节|' +
    '2024-02-15:春节|2024-02-16:春节|2024-02-17:春节|2024-04-04:清明节|2024-04-05:清明节|2024-04-06:清明节|' +
    '2024-05-01:劳动节|2024-05-02:劳动节|2024-05-03:劳动节|2024-05-04:劳动节|2024-05-05:劳动节|' +
    '2024-06-10:端午节|2024-09-15:中秋节|2024-09-16:中秋节|2024-09-17:中秋节|' +
    '2024-10-01:国庆节|2024-10-02:国庆节|2024-10-03:国庆节|2024-10-04:国庆节|2024-10-05:国庆节|' +
    '2024-10-06:国庆节|2024-10-07:国庆节',
    '2024-02-04:春节补班|2024-02-18:春节补班|2024-04-07:清明节补班|2024-04-28:劳动节补班|' +
    '2024-05-11:劳动节补班|2024-09-14:中秋节补班|2024-09-29:国庆节补班|2024-10-12:国庆节补班'
  ],
  [
    '2025',
    '2025-01-01:元旦|2025-01-28:春节|2025-01-29:春节|2025-01-30:春节|2025-01-31:春节|2025-02-01:春节|' +
    '2025-02-02:春节|2025-02-03:春节|2025-02-04:春节|2025-04-04:清明节|2025-04-05:清明节|2025-04-06:清明节|' +
    '2025-05-01:劳动节|2025-05-02:劳动节|2025-05-03:劳动节|2025-05-04:劳动节|2025-05-05:劳动节|' +
    '2025-05-31:端午节|2025-06-01:端午节|2025-06-02:端午节|' +
    '2025-10-01:国庆节、中秋节|2025-10-02:国庆节、中秋节|2025-10-03:国庆节、中秋节|' +
    '2025-10-04:国庆节、中秋节|2025-10-05:国庆节、中秋节|2025-10-06:国庆节、中秋节|' +
    '2025-10-07:国庆节、中秋节|2025-10-08:国庆节、中秋节',
    '2025-01-26:春节补班|2025-02-08:春节补班|2025-04-27:劳动节补班|2025-09-28:国庆节补班|' +
    '2025-10-11:国庆节补班'
  ],
  [
    '2026',
    '2026-01-01:元旦|2026-01-02:元旦|2026-01-03:元旦|2026-02-15:春节|2026-02-16:春节|2026-02-17:春节|' +
    '2026-02-18:春节|2026-02-19:春节|2026-02-20:春节|2026-02-21:春节|2026-02-22:春节|2026-02-23:春节|' +
    '2026-04-04:清明节|2026-04-05:清明节|2026-04-06:清明节|2026-05-01:劳动节|2026-05-02:劳动节|' +
    '2026-05-03:劳动节|2026-05-04:劳动节|2026-05-05:劳动节|2026-06-19:端午节|2026-06-20:端午节|' +
    '2026-06-21:端午节|2026-09-25:中秋节|2026-09-26:中秋节|2026-09-27:中秋节|' +
    '2026-10-01:国庆节|2026-10-02:国庆节|2026-10-03:国庆节|2026-10-04:国庆节|2026-10-05:国庆节|' +
    '2026-10-06:国庆节|2026-10-07:国庆节',
    '2026-01-04:元旦补班|2026-02-14:春节补班|2026-02-28:春节补班|2026-05-09:劳动节补班|' +
    '2026-09-20:国庆节补班|2026-10-10:国庆节补班'
  ],
  [
    '2027',
    '2027-01-01:元旦|2027-01-02:元旦|2027-01-03:元旦|2027-02-05:春节|2027-02-06:春节|2027-02-07:春节|' +
    '2027-02-08:春节|2027-02-09:春节|2027-02-10:春节|2027-02-11:春节|2027-02-12:春节|2027-02-13:春节|' +
    '2027-04-03:清明节|2027-04-04:清明节|2027-04-05:清明节|2027-05-01:劳动节|2027-05-02:劳动节|' +
    '2027-05-03:劳动节|2027-05-04:劳动节|2027-05-05:劳动节|2027-06-09:端午节|2027-09-15:中秋节|' +
    '2027-10-01:国庆节|2027-10-02:国庆节|2027-10-03:国庆节|2027-10-04:国庆节|2027-10-05:国庆节|' +
    '2027-10-06:国庆节|2027-10-07:国庆节',
    '2027-01-31:春节补班|2027-02-14:春节补班|2027-05-08:劳动节补班|2027-09-26:国庆节补班|' +
    '2027-10-09:国庆节补班'
  ]
];

const PREF_FILE: string = 'sleepy_prefs';
const KEY_HOLIDAY_OVERRIDES: string = 'holiday_overrides';

// ─── 静态表取数 ────────────────────────────────────────────────────────

/** 静态表是否覆盖该年 */
export function holidayRulesAvailableForYear(year: number): boolean {
  for (const raw of RAW_TABLE) {
    if (Number(raw[0]) === year) return true;
  }
  return false;
}

/** "yyyy-MM-dd" */
export function holidayDateKey(date: Date): string {
  const y: number = date.getFullYear();
  const m: string = String(date.getMonth() + 1).padStart(2, '0');
  const d: string = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function parseRawEntries(raw: string, kind: HolidayDateKind): HolidayRuleEntry[] {
  const out: HolidayRuleEntry[] = [];
  if (raw.length === 0) return out;
  const parts: string[] = raw.split('|');
  for (const part of parts) {
    if (part.length === 0) continue;
    const idx: number = part.indexOf(':');
    const date: string = idx >= 0 ? part.substring(0, idx) : part;
    const name: string = idx >= 0 ? part.substring(idx + 1) : '';
    if (date.length !== 10) continue;
    out.push(new HolidayRuleEntry(date, name, kind));
  }
  return out;
}

function rawForYear(year: number, column: number): string {
  for (const raw of RAW_TABLE) {
    if (Number(raw[0]) === year) return raw[column];
  }
  return '';
}

/** 某年的静态条目全集(法定节假日 + 调休补班日), 按日期升序 */
export function holidayRuleEntriesForYear(year: number): HolidayRuleEntry[] {
  const out: HolidayRuleEntry[] = [];
  const publicEntries: HolidayRuleEntry[] =
    parseRawEntries(rawForYear(year, 1), HolidayDateKind.PUBLIC_HOLIDAY);
  for (const e of publicEntries) {
    out.push(e);
  }
  const workdayEntries: HolidayRuleEntry[] =
    parseRawEntries(rawForYear(year, 2), HolidayDateKind.MAKEUP_WORKDAY);
  for (const e of workdayEntries) {
    out.push(e);
  }
  out.sort((a: HolidayRuleEntry, b: HolidayRuleEntry): number => {
    if (a.date < b.date) return -1;
    if (a.date > b.date) return 1;
    return 0;
  });
  return out;
}

/** 某年的法定节假日集合: "yyyy-MM-dd" → 节日名 */
export function publicHolidaysForYear(year: number): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  for (const e of parseRawEntries(rawForYear(year, 1), HolidayDateKind.PUBLIC_HOLIDAY)) {
    map.set(e.date, e.name);
  }
  return map;
}

/** 某年的调休补班日集合: "yyyy-MM-dd" → 节日名 */
export function transferWorkdaysForYear(year: number): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  for (const e of parseRawEntries(rawForYear(year, 2), HolidayDateKind.MAKEUP_WORKDAY)) {
    map.set(e.date, e.name);
  }
  return map;
}

// ─── 覆盖段编解码 ──────────────────────────────────────────────────────

/** 解码 KEY_HOLIDAY_OVERRIDES 的 JSON 数组 */
export function decodeHolidayOverrides(json: string): HolidayOverrideEntry[] {
  const out: HolidayOverrideEntry[] = [];
  if (json.length === 0) return out;
  let arr: Object[] = [];
  try {
    arr = JSON.parse(json) as Object[];
  } catch (e) {
    console.error('HolidayRules: decodeHolidayOverrides parse failed', e);
    return out;
  }
  for (const item of arr) {
    const obj: Record<string, Object> = item as Record<string, Object>;
    const id: string = (obj['id'] as string) || '';
    const type: string = (obj['type'] as string) || '';
    const start: string = (obj['start'] as string) || '';
    const end: string = (obj['end'] as string) || '';
    if (id.length === 0 || start.length === 0 || end.length === 0) continue;
    if (type !== HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY &&
      type !== HOLIDAY_OVERRIDE_TRANSFER_WORKDAY &&
      type !== HOLIDAY_OVERRIDE_REMOVED) {
      continue;
    }
    const entry = new HolidayOverrideEntry(id, (obj['name'] as string) || '', start, end, type);
    entry.sourceKey = (obj['sourceKey'] as string) || '';
    out.push(entry);
  }
  return out;
}

/** 编码覆盖段数组为 JSON(与 decodeHolidayOverrides 互逆) */
export function encodeHolidayOverrides(entries: HolidayOverrideEntry[]): string {
  const items: string[] = [];
  for (const e of entries) {
    items.push(`{"id":${jsonStr(e.id)},"name":${jsonStr(e.name)},"start":${jsonStr(e.start)},` +
      `"end":${jsonStr(e.end)},"type":${jsonStr(e.type)},"sourceKey":${jsonStr(e.sourceKey)}}`);
  }
  return `[${items.join(',')}]`;
}

function jsonStr(s: string): string {
  let out: string = '"';
  for (let i = 0; i < s.length; i++) {
    const ch: string = s.charAt(i);
    const code: number = s.charCodeAt(i);
    if (ch === '"') out += '\\"';
    else if (ch === '\\') out += '\\\\';
    else if (ch === '\n') out += '\\n';
    else if (ch === '\r') out += '\\r';
    else if (ch === '\t') out += '\\t';
    else if (code < 0x20) out += `\\u${code.toString(16).padStart(4, '0')}`;
    else out += ch;
  }
  return out + '"';
}

/** 读偏好里的覆盖段 */
export function readHolidayOverrides(context: Context): HolidayOverrideEntry[] {
  try {
    const prefs: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: PREF_FILE });
    if (!prefs) return [];
    const raw: string = PrefsMirror.resolve<string>(PREF_FILE, KEY_HOLIDAY_OVERRIDES,
      (prefs.getSync(KEY_HOLIDAY_OVERRIDES, '[]') as string) || '[]', '[]');
    return decodeHolidayOverrides(raw);
  } catch (e) {
    console.error('HolidayRules: readHolidayOverrides failed', e);
    return [];
  }
}

/** 写偏好里的覆盖段 */
export function writeHolidayOverrides(context: Context, entries: HolidayOverrideEntry[]): void {
  PrefsMirror.set(PREF_FILE, KEY_HOLIDAY_OVERRIDES, encodeHolidayOverrides(entries));
  try {
    const prefs: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: PREF_FILE });
    if (!prefs) return;
    prefs.putSync(KEY_HOLIDAY_OVERRIDES, encodeHolidayOverrides(entries));
    persistPrefs(prefs, 'HolidayRules');
  } catch (e) {
    console.error('HolidayRules: writeHolidayOverrides failed', e);
  }
}

// ─── 判定 ──────────────────────────────────────────────────────────────

function parseDate(str: string): Date {
  const parts: string[] = str.split('-');
  const y: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  const d: number = Number(parts[2]);
  if (isNaN(y) || isNaN(m) || isNaN(d)) return new Date(NaN);
  return new Date(y, m - 1, d);
}

function expandRange(start: string, end: string, into: Map<string, string>, name: string): void {
  if (start.length === 0 || end.length === 0) return;
  const s: Date = parseDate(start);
  const e: Date = parseDate(end);
  if (isNaN(s.getTime()) || isNaN(e.getTime())) return;
  const cur: Date = new Date(s.getFullYear(), s.getMonth(), s.getDate());
  const last: Date = new Date(e.getFullYear(), e.getMonth(), e.getDate());
  if (cur.getTime() > last.getTime()) return;
  while (cur.getTime() <= last.getTime()) {
    into.set(holidayDateKey(cur), name);
    cur.setDate(cur.getDate() + 1);
  }
}

/**
 * 合并静态表与用户覆盖段, 得到某年的最终法定节假日集合。
 * - type=public_holiday → 整段加入
 * - type=removed → 从静态表里移除该段
 * - type=transfer_workday → 不影响法定节假日集合
 */
export function resolvePublicHolidays(year: number, overrides: HolidayOverrideEntry[]): Map<string, string> {
  const map: Map<string, string> = publicHolidaysForYear(year);
  for (const ov of overrides) {
    if (ov.type === HOLIDAY_OVERRIDE_REMOVED) {
      const removed: Map<string, string> = new Map<string, string>();
      expandRange(ov.start, ov.end, removed, ov.name);
      const removedKeys: string[] = Array.from(removed.keys());
      for (const key of removedKeys) {
        map.delete(key);
      }
    }
  }
  for (const ov of overrides) {
    if (ov.type !== HOLIDAY_OVERRIDE_PUBLIC_HOLIDAY) continue;
    expandRange(ov.start, ov.end, map, ov.name.length > 0 ? ov.name : resLabel('utl_holiday_custom_holiday'));
  }
  return map;
}

/** 某年的最终补班日集合 = 静态补班日 + 用户覆盖段(transfer_workday) */
export function resolveMakeupWorkdays(year: number, overrides: HolidayOverrideEntry[]): Map<string, string> {
  const map: Map<string, string> = transferWorkdaysForYear(year);
  for (const ov of overrides) {
    if (ov.type !== HOLIDAY_OVERRIDE_TRANSFER_WORKDAY) continue;
    expandRange(ov.start, ov.end, map, ov.name.length > 0 ? ov.name : resLabel('utl_holiday_custom_workday'));
  }
  return map;
}

/** 该日期是否周六/周日 */
export function isWeekend(date: Date): boolean {
  const dow: number = date.getDay();
  return dow === 0 || dow === 6;
}

/**
 * 纯判定 — 不依赖上下文, 调用方自己传覆盖段。
 *
 * 规则(与 Android HolidayReminderPolicy.classify 同口径):
 *   1. 补班日 → MAKEUP_WORKDAY
 *   2. 法定节假日且落在周六/周日 → TRANSFER_HOLIDAY(调休放假日)
 *   3. 法定节假日 → PUBLIC_HOLIDAY
 *   4. 周六/周日 → ORDINARY_WEEKEND
 *   5. 其余 → NORMAL_WEEKDAY
 *   静态表不覆盖该年 → DATA_UNAVAILABLE
 */
export function holidayDateKind(date: Date, overrides: HolidayOverrideEntry[]): HolidayDateKind {
  const year: number = date.getFullYear();
  if (!holidayRulesAvailableForYear(year)) return HolidayDateKind.DATA_UNAVAILABLE;
  const key: string = holidayDateKey(date);
  const workdays: Map<string, string> = resolveMakeupWorkdays(year, overrides);
  if (workdays.has(key)) return HolidayDateKind.MAKEUP_WORKDAY;
  const holidays: Map<string, string> = resolvePublicHolidays(year, overrides);
  if (holidays.has(key)) {
    return isWeekend(date) ? HolidayDateKind.TRANSFER_HOLIDAY : HolidayDateKind.PUBLIC_HOLIDAY;
  }
  if (isWeekend(date)) return HolidayDateKind.ORDINARY_WEEKEND;
  return HolidayDateKind.NORMAL_WEEKDAY;
}

/** 纯判定(无覆盖段) */
export function holidayDateKindOf(date: Date): HolidayDateKind {
  return holidayDateKind(date, []);
}

/** 该日期是否法定节假日 */
export function isPublicHoliday(date: Date, overrides: HolidayOverrideEntry[] = []): boolean {
  const kind: HolidayDateKind = holidayDateKind(date, overrides);
  return kind === HolidayDateKind.PUBLIC_HOLIDAY || kind === HolidayDateKind.TRANSFER_HOLIDAY;
}

/** 该日期是否补班日 */
export function isMakeupWorkday(date: Date, overrides: HolidayOverrideEntry[] = []): boolean {
  return holidayDateKind(date, overrides) === HolidayDateKind.MAKEUP_WORKDAY;
}

/** 该日期是否普通周末 */
export function isOrdinaryWeekend(date: Date, overrides: HolidayOverrideEntry[] = []): boolean {
  return holidayDateKind(date, overrides) === HolidayDateKind.ORDINARY_WEEKEND;
}

/** 该日期的节日名; 无则空串 */
export function holidayNameOn(date: Date, overrides: HolidayOverrideEntry[] = []): string {
  const year: number = date.getFullYear();
  const key: string = holidayDateKey(date);
  const workdays: Map<string, string> = resolveMakeupWorkdays(year, overrides);
  const wd: string | undefined = workdays.get(key);
  if (wd !== undefined) return wd;
  const holidays: Map<string, string> = resolvePublicHolidays(year, overrides);
  const h: string | undefined = holidays.get(key);
  if (h !== undefined) return h;
  return '';
}

/** 分类的可读名 — 资源化: 法定节假日用 Android holiday_type_holiday 同名键, 其余为鸿蒙新键 */
export function holidayKindLabel(kind: HolidayDateKind): string {
  switch (kind) {
    case HolidayDateKind.PUBLIC_HOLIDAY:
      return resLabel('holiday_type_holiday');
    case HolidayDateKind.TRANSFER_HOLIDAY:
      return resLabel('utl_holiday_kind_transfer_holiday');
    case HolidayDateKind.MAKEUP_WORKDAY:
      return resLabel('utl_holiday_kind_makeup_workday');
    case HolidayDateKind.ORDINARY_WEEKEND:
      return resLabel('utl_holiday_kind_ordinary_weekend');
    case HolidayDateKind.DATA_UNAVAILABLE:
      return resLabel('utl_holiday_kind_data_unavailable');
    default:
      return resLabel('utl_holiday_kind_normal_weekday');
  }
}

// ─── 节假日灰显判定 ────────────────────────────────────────────────────
//
// 对齐 Android util/HolidayManager.kt 的 decideGrey / fastComputeGreyDays,
// 以及 ui/screen/schedule/SchedulePresentationCache.kt 的 weekGreyDays。
//
// Android 出处(逐条核对过):
//   HolidayManager.kt:339  decideGrey(date, holidays, workdays, greyHoliday,
//                          greyWeekend, ignoreWorkday, dateHasTransfer)
//     - dateHasTransfer 为真 → 永不灰 (issue#44: 命中调休映射的放假日那天要上课)
//     - greyHoliday 且 date ∈ holidays → 灰
//     - greyWeekend 且是周六/周日 → 灰; 但 ignoreWorkday 且 date ∈ workdays → 不灰
//   HolidayManager.kt:122  fastComputeGreyDays(...) 一次算一周七天
//   SchedulePresentationCache.kt:112  weekGreyDays(...) 返回「一周里要灰的星期几」
//
// 与 Android 的差异(必须让调用方知晓):
//   - Android 的 holidays 集合来自联网拉取的 holiday-calendar + 用户覆盖段;
//     鸿蒙端的数据源是本文件的静态表(2024-2027) + 用户覆盖段, 见文件头注释。
//   - issue#44 调休映射豁免已实现: 传入该表 transfers 后, 命中映射的放假日永不灰,
//     映射 targetDate 并入补班日集合参与周末豁免 (Android shouldGrey :177-185 同口径)。

/** 灰显判定所需的三个开关 — 对齐 Android decideGrey 的三个布尔入参 */
export class HolidayGreyOptions {
  /** 法定节假日置灰 (Android: greyHoliday) */
  greyHoliday: boolean = true;
  /** 周末置灰 (Android: greyWeekend) */
  greyWeekend: boolean = true;
  /** 忽略补班日 (Android: ignoreWorkday) — 只在周末置灰分支起作用 */
  ignoreWorkday: boolean = true;

  constructor(greyHoliday: boolean = true, greyWeekend: boolean = true, ignoreWorkday: boolean = true) {
    this.greyHoliday = greyHoliday;
    this.greyWeekend = greyWeekend;
    this.ignoreWorkday = ignoreWorkday;
  }
}

/**
 * 单日灰显判定 — 对齐 Android HolidayManager.decideGrey (HolidayManager.kt:339)
 * 经 shouldGrey (:165-190) 的 tableId+transfers 入口。
 *
 * @param date 目标日期
 * @param overrides 用户覆盖段 (读自 KEY_HOLIDAY_OVERRIDES)
 * @param options 三个开关
 * @param transfers 该课表的调休映射; 空 = 不感知映射 (Android tableId=null 同义)
 * @returns true = 该日应置灰
 */
export function shouldGreyDate(
  date: Date,
  overrides: HolidayOverrideEntry[],
  options: HolidayGreyOptions,
  transfers: HolidayTransferEntry[] = []
): boolean {
  // 两个开关都关 → 一律不灰 (Android HolidayManager.kt:130 的早退)
  if (!options.greyHoliday && !options.greyWeekend) return false;

  const year: number = date.getFullYear();
  const key: string = holidayDateKey(date);

  // issue#44: 命中调休映射的放假日 = 那天要上课, 永不灰 (Android decideGrey:349)
  for (const t of transfers) {
    if (t.sourceDate === key) return false;
  }

  // 法定节假日分支 — 对齐 Android decideGrey 的 "greyHoliday && date in holidays"
  if (options.greyHoliday) {
    const holidays: Map<string, string> = resolvePublicHolidays(year, overrides);
    if (holidays.has(key)) return true;
  }

  // 周末分支 — 对齐 Android decideGrey 的 "greyWeekend && isWeekend(date)"
  if (options.greyWeekend && isWeekend(date)) {
    // 补班日豁免 — 对齐 Android 的 "ignoreWorkday && date in workdays → 不灰";
    // 补班日集合 = 网络法定补班日 + 映射 targetDate (Android shouldGrey :180-185)
    if (options.ignoreWorkday) {
      const workdays: Map<string, string> = resolveMakeupWorkdays(year, overrides);
      if (workdays.has(key)) return false;
      for (const t of transfers) {
        if (t.targetDate === key) return false;
      }
    }
    return true;
  }
  return false;
}

/**
 * 一周七天的灰显判定 — 对齐 Android HolidayManager.fastComputeGreyDays
 * (HolidayManager.kt:122) 与 SchedulePresentationCache.weekGreyDays
 * (SchedulePresentationCache.kt:112)。
 *
 * @param startDate 课表起始日期 "yyyy-MM-dd" (Android: table.startDate)
 * @param week 周次, 1 起 (Android: week, 与 weekGreyDays 的 week 同口径)
 * @param overrides 用户覆盖段
 * @param options 三个开关
 * @param transfers 该课表的调休映射; 空 = 不感知映射 (Android tableId=null 同义)
 * @returns 要置灰的星期几集合 (1=周一 ... 7=周日); 空集 = 本周不灰
 *
 * 周内七天的日期算法 — 与 Android 的 DateUtils.dateOfWeek 同式:
 *   date = 起始日期 + (week-1) 周 + (dayOfWeek-1) 天
 *
 * 与 Android 的一处刻意差异(必须让调用方知晓):
 *   Android 的 dateOfWeek 先做 mondayOf(startDate) 归一, 因为 Android 写库时
 *   用 DateUtils.normalizeStartDate 把课表起始日期归一到周一(DateUtils.kt:61),
 *   mondayOf 是恒等变换。
 *   鸿蒙端写库不归一(EditTablePage 允许用户手填任意日期), 若这里再归一,
 *   灰显的星期几就会和课表实际摆出来的课程错位。
 *   所以本函数用起始日期原值, 与鸿蒙端 utils/DateUtils.dateOfWeek 逐字一致,
 *   保证灰显和课程落在同一天。起始日期恰好是周一时, 两端完全相同。
 */
export function greyDaysForWeek(
  startDate: string,
  week: number,
  overrides: HolidayOverrideEntry[],
  options: HolidayGreyOptions,
  transfers: HolidayTransferEntry[] = []
): Set<number> {
  const result: Set<number> = new Set<number>();
  if (startDate.length === 0) return result;
  // 两个开关都关 → 直接返回空集 (Android HolidayManager.kt:130 的早退)
  if (!options.greyHoliday && !options.greyWeekend) return result;

  // 起始日期解析失败 → 不灰 (与 Android 解析失败时返回空集同语义)
  const start: Date = parseDate(startDate);
  if (isNaN(start.getTime())) return result;

  for (let day: number = 1; day <= 7; day++) {
    const date: Date = new Date(
      start.getFullYear(), start.getMonth(), start.getDate() + (week - 1) * 7 + (day - 1));
    if (shouldGreyDate(date, overrides, options, transfers)) {
      result.add(day);
    }
  }
  return result;
}

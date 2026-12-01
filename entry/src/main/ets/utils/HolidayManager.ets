/**
 * HolidayManager — 联网按年拉取法定节假日数据(提醒拦截数据面, Android #143 同源)
 *
 * 移植自 Android 真源 util/HolidayManager.kt 的取数层:
 *   API: https://unpkg.com/holiday-calendar/data/CN/{year}.json
 *   格式: {"year":2025,"region":"CN","dates":[{"date":"2025-01-01","name":"元旦","type":"public_holiday"}]}
 *   类型: public_holiday(法定节假日) / transfer_workday(调休补班日)
 *
 * 取数顺序(1:1): 内存缓存 → 磁盘缓存(拉成功一次即落盘, 进程重启后仍有效) → 网络。
 * 空年份(该年确实无数据)也视为已缓存; 网络失败不缓存失败态。
 *
 * 与 Android 的差异(平台现实, 如实记档):
 *   - Android decide 链路全 suspend, 本端 HolidayReminderPolicy 判定入口是同步函数
 *     (被 CourseReminderWindow/ClassDndScheduler 的同步闭包消费), 所以取数拆成两级:
 *       await HolidayManager.ensureYearLoaded(...) 预热(排程/对账等 async 入口调用);
 *       同步判定只读缓存(HolidayManager.peekYearEntries → 内存+磁盘), 行为与 Android
 *       getCachedYearEntries 的"cache-only 快路径"一致, 预热后与 Android 同值。
 *   - Android 磁盘缓存落在 SharedPreferences("sleepy_prefs"), 本端同名偏好文件同键, 语义一致。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';

const TAG = 'HolidayManager';

/** API 条目类型 — 对齐 Android HolidayManager.TYPE_PUBLIC_HOLIDAY / TYPE_TRANSFER_WORKDAY */
export const TYPE_PUBLIC_HOLIDAY: string = 'public_holiday';
export const TYPE_TRANSFER_WORKDAY: string = 'transfer_workday';

const BASE_URL: string = 'https://unpkg.com/holiday-calendar/data/CN/';
const PREF_FILE: string = 'sleepy_prefs';
const CACHE_KEY_PREFIX: string = 'holiday_entries_';
const CACHE_LOADED_SUFFIX: string = '_loaded';
const CONNECT_TIMEOUT_MS: number = 5000;
const READ_TIMEOUT_MS: number = 5000;

/** 带名称的节假日/补班日条目 — 对齐 Android HolidayEntry */
export class HolidayEntry {
  /** "yyyy-MM-dd" */
  date: string = '';
  name: string = '';
  /** public_holiday / transfer_workday */
  type: string = '';
}

/** 某年数据是否拉取失败(内存态) — 对齐 Android yearFetchFailed */
const yearFetchFailed: Map<number, boolean> = new Map<number, boolean>();
/** 内存缓存 — 对齐 Android entriesCache */
const entriesCache: Map<number, HolidayEntry[]> = new Map<number, HolidayEntry[]>();
/** 并发去重: 同一年同时只发一个网络请求 */
const inFlight: Map<number, Promise<HolidayEntry[]>> = new Map<number, Promise<HolidayEntry[]>>();

/** "yyyy-MM-dd" */
export function holidayManagerFormatDate(date: Date): string {
  const y: number = date.getFullYear();
  const m: string = String(date.getMonth() + 1).padStart(2, '0');
  const d: string = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** 磁盘缓存读取 — 对齐 Android diskCache: loaded 标记与数据同写, 空年份也视为已缓存 */
function diskCache(context: Context, year: number): HolidayEntry[] | null {
  try {
    const prefs: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: PREF_FILE });
    if (!prefs) return null;
    const loaded: boolean = prefs.getSync(`${CACHE_KEY_PREFIX}${year}${CACHE_LOADED_SUFFIX}`, false) === true;
    if (!loaded) return null;
    const json: string = (prefs.getSync(`${CACHE_KEY_PREFIX}${year}`, '') as string) || '';
    if (json.length === 0) return [];
    const arr: Object[] = JSON.parse(json) as Object[];
    const entries: HolidayEntry[] = [];
    for (const item of arr) {
      const obj: Record<string, Object> = item as Record<string, Object>;
      const entry = new HolidayEntry();
      entry.date = (obj['date'] as string) || '';
      entry.name = (obj['name'] as string) || '';
      entry.type = (obj['type'] as string) || '';
      if (entry.date === '') continue;
      entries.push(entry);
    }
    return entries;
  } catch (e) {
    console.error(`${TAG}: diskCache failed`, e);
    return null;
  }
}

/** 磁盘缓存写入 — 对齐 Android writeDiskCache */
function writeDiskCache(context: Context, year: number, entries: HolidayEntry[]): void {
  try {
    const prefsHandle: preferences.Preferences | undefined =
      preferences.getPreferencesSync(context, { name: PREF_FILE });
    if (!prefsHandle) return;
    const items: string[] = [];
    for (const e of entries) {
      items.push(`{"date":${JSON.stringify(e.date)},"name":${JSON.stringify(e.name)},"type":${JSON.stringify(e.type)}}`);
    }
    prefsHandle.putSync(`${CACHE_KEY_PREFIX}${year}`, `[${items.join(',')}]`);
    prefsHandle.putSync(`${CACHE_KEY_PREFIX}${year}${CACHE_LOADED_SUFFIX}`, true);
    prefsHandle.flush();
  } catch (e) {
    console.error(`${TAG}: writeDiskCache failed`, e);
  }
}

/** 网络拉取某年条目 — 对齐 Android fetchEntries (HttpURLConnection) */
async function fetchEntries(year: number): Promise<HolidayEntry[]> {
  const request = http.createHttp();
  try {
    const response = await request.request(`${BASE_URL}${year}.json`, {
      method: http.RequestMethod.GET,
      header: {
        'User-Agent': 'Sleepy-HarmonyOS'
      } as Record<string, string>,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: CONNECT_TIMEOUT_MS,
      readTimeout: READ_TIMEOUT_MS,
      usingCache: false
    });
    if (response.responseCode !== 200) {
      throw new Error(`holiday-calendar HTTP ${response.responseCode}`);
    }
    const raw: Object = response.result;
    if (typeof raw !== 'string') {
      throw new Error('holiday-calendar payload not text');
    }
    const payload = JSON.parse(raw as string) as Record<string, Object>;
    const dates: Object[] = (payload['dates'] as Object[]) || [];
    const entries: HolidayEntry[] = [];
    for (const item of dates) {
      const obj: Record<string, Object> = item as Record<string, Object>;
      const date: string = (obj['date'] as string) || '';
      const name: string = (obj['name'] as string) || '';
      const type: string = (obj['type'] as string) || '';
      if (date === '') continue;
      if (type !== TYPE_PUBLIC_HOLIDAY && type !== TYPE_TRANSFER_WORKDAY) continue;
      const entry = new HolidayEntry();
      entry.date = date;
      entry.name = name;
      entry.type = type;
      entries.push(entry);
    }
    return entries;
  } finally {
    request.destroy();
  }
}

/**
 * 取某年全部原始网络条目 — 对齐 Android getYearEntries:
 * 内存 → 磁盘 → 网络; 成功(含空年份)才落盘, 网络失败不缓存失败态。
 * 同一年并发请求去重为一次网络调用。
 */
export async function getYearEntries(context: Context, year: number): Promise<HolidayEntry[]> {
  const cached: HolidayEntry[] | undefined = entriesCache.get(year);
  if (cached !== undefined) return cached;
  const disk: HolidayEntry[] | null = diskCache(context, year);
  if (disk !== null) {
    entriesCache.set(year, disk);
    return disk;
  }
  const pending: Promise<HolidayEntry[]> | undefined = inFlight.get(year);
  if (pending !== undefined) return pending;
  const task: Promise<HolidayEntry[]> = fetchEntries(year)
    .then((entries: HolidayEntry[]): HolidayEntry[] => {
      entriesCache.set(year, entries);
      yearFetchFailed.delete(year);
      writeDiskCache(context, year, entries);
      return entries;
    })
    .catch((e: Object): HolidayEntry[] => {
      console.error(`${TAG}: fetchEntries(${year}) failed`, e);
      yearFetchFailed.set(year, true);
      return [];
    });
  inFlight.set(year, task);
  return task;
}

/**
 * 预热某年数据(async 入口在同步判定前调用) — 预热后 peekYearEntries 与
 * Android getYearData 后的缓存读同值。
 */
export async function ensureYearLoaded(context: Context, years: number[]): Promise<void> {
  const tasks: Promise<HolidayEntry[]>[] = [];
  for (const year of years) {
    tasks.push(getYearEntries(context, year));
  }
  await Promise.all(tasks);
}

/** Cache-only 快路径 — 对齐 Android peekYearEntries/getCachedYearEntries: 只读内存+磁盘 */
export function peekYearEntries(context: Context, year: number): HolidayEntry[] {
  const cached: HolidayEntry[] | undefined = entriesCache.get(year);
  if (cached !== undefined) return cached;
  const disk: HolidayEntry[] | null = diskCache(context, year);
  if (disk !== null) {
    entriesCache.set(year, disk);
    return disk;
  }
  return [];
}

/** 某年数据是否因网络原因拉取失败 — 对齐 Android isYearFetchFailed */
export function isYearFetchFailed(year: number): boolean {
  return yearFetchFailed.get(year) === true;
}

/**
 * 当年数据是否可作权威 — 对齐 Android HolidayManager.yearData 的 available 语义:
 * 有缓存(内存或磁盘)即视为可用; 无缓存且未失败(如从未拉过)时, 与 Android
 * "hasCachedData=false && fetchFailed=false → available=true" 的语义一致(放行提醒)。
 */
export function yearDataAvailable(context: Context, year: number): boolean {
  const cached: HolidayEntry[] | undefined = entriesCache.get(year);
  if (cached !== undefined) return true;
  return diskCache(context, year) !== null || !isYearFetchFailed(year);
}

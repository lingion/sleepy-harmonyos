/**
 * HolidayManager — 节假日数据联网拉取层 + 网络段合并纯函数
 *
 * 对齐 Android util/HolidayManager.kt 的取数核 (getYearEntries / refreshYearEntries /
 * parseEntries / 内存+磁盘缓存 / yearFetchFailed) 与 util/HolidayRange.kt 的段模型
 * (aggregateSegments / mergeSegments / REMOVED 哨兵 / sourceKey 挂接)。
 *
 * API: https://unpkg.com/holiday-calendar/data/CN/{year}.json
 * 格式: {"year":2025,"region":"CN","dates":[{"date":"2025-01-01","name":"元旦","type":"public_holiday"}]}
 *
 * 与 Android 的差异(必须让调用方知晓):
 *   - Android 判定层(灰显/提醒)直接消费本管理器; 鸿蒙判定层(utils/HolidayRules.ets)
 *     仍走静态表 + 覆盖段, 本管理器先服务节假日设置页, 判定接线由提醒波次完成。
 *   - 鸿蒙有静态表兜底: 静态表年份(2024-2027)在网络不可用时回退静态表
 *     (HOLIDAY_RULE_YEARS, 数据同样来自 holiday-calendar CN), Android 无此层。
 *   - 段模型复用 HolidayOverrideEntry(与 Android HolidayRange 同一 JSON 格式),
 *     编解码走 HolidayRules.ets 既有的 read/writeHolidayOverrides, 不重复造轮子。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { systemDateTime } from '@kit.BasicServicesKit';
import {
  HolidayDateKind,
  HolidayOverrideEntry,
  HOLIDAY_RULE_YEARS,
  HOLIDAY_OVERRIDE_REMOVED,
  holidayRuleEntriesForYear
} from './HolidayRules';
import { registerDiskReloadHook } from './AppPrefs';
import { persistPrefs, PrefsMirror } from './PrefsMirror';

/** API 条目类型: 法定节假日 / 补班日(周末但要上课) — 与 Android HolidayManager 常量一致 */
export const TYPE_PUBLIC_HOLIDAY: string = 'public_holiday';
export const TYPE_TRANSFER_WORKDAY: string = 'transfer_workday';

const BASE_URL = 'https://unpkg.com/holiday-calendar/data/CN/';
const PREFS_NAME = 'sleepy_prefs';
const CONNECT_TIMEOUT_MS = 5000;
const READ_TIMEOUT_MS = 5000;
const CACHE_KEY_PREFIX = 'holiday_entries_';
const CACHE_LOADED_SUFFIX = '_loaded';

/** 带名称的节假日/补班日条目 — 对齐 Android HolidayEntry */
export class HolidayEntry {
  /** "yyyy-MM-dd" */
  date: string = '';
  name: string = '';
  /** public_holiday / transfer_workday */
  type: string = '';

  constructor(date: string = '', name: string = '', type: string = '') {
    this.date = date;
    this.name = name;
    this.type = type;
  }
}

/** 某年数据可用性 — 对齐 Android HolidayYearData.available 语义 */
export class HolidayYearData {
  entries: HolidayEntry[] = [];
  available: boolean = false;
}

// ─── 内存缓存 ─────────────────────────────────────────────────────────

const entriesCache: Map<number, HolidayEntry[]> = new Map();
const yearFetchFailed: Map<number, boolean> = new Map();
/** 断网时用静态表顶上的年份 → 顶上的时刻; 过了间隔再取时重新联网, 不让整个进程一直停在静态表 */
const staticFallbackAt: Map<number, number> = new Map();
const STATIC_FALLBACK_RETRY_MS: number = 10 * 60 * 1000;
/** 静态表之外的年份拉取失败的单调时刻 (毫秒), 冷却期内不再发请求 */
const yearFailedAt: Map<number, number> = new Map();
const FAILURE_COOLDOWN_MS: number = 5 * 60 * 1000;

/** 单调时钟, 不受改系统时间影响 */
function monotonicMs(): number {
  return systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE);
}

// 另一个进程改过偏好文件后, 解析结果要跟着重读
registerDiskReloadHook((): void => {
  entriesCache.clear();
  staticFallbackAt.clear();
  yearFailedAt.clear();
});

function useStaticFallback(year: number): HolidayEntry[] {
  const fallback: HolidayEntry[] = staticYearEntries(year);
  entriesCache.set(year, fallback);
  staticFallbackAt.set(year, Date.now());
  return fallback;
}

/** 某年数据是否因网络原因拉取失败 — 对齐 Android isYearFetchFailed */
export function isYearFetchFailed(year: number): boolean {
  return yearFetchFailed.get(year) === true;
}

// ─── 静态表兜底 (鸿蒙侧独有: 离线仍可用 2024-2027) ────────────────────

/** 静态表是否覆盖该年 */
export function staticHolidayAvailableForYear(year: number): boolean {
  return HOLIDAY_RULE_YEARS.indexOf(year) >= 0;
}

/** 静态表条目转为 API 同构条目 (type 字符串口径) */
export function staticYearEntries(year: number): HolidayEntry[] {
  const out: HolidayEntry[] = [];
  for (const e of holidayRuleEntriesForYear(year)) {
    const type: string =
      e.kind === HolidayDateKind.MAKEUP_WORKDAY ? TYPE_TRANSFER_WORKDAY : TYPE_PUBLIC_HOLIDAY;
    out.push(new HolidayEntry(e.date, e.name, type));
  }
  return out;
}

// ─── 磁盘缓存 — 与 Android 同文件同键 (sleepy_prefs / holiday_entries_{year}) ──

function diskCache(context: Context, year: number): HolidayEntry[] | null {
  let prefs: preferences.Preferences | undefined;
  try {
    prefs = preferences.getPreferencesSync(context, { name: PREFS_NAME });
  } catch (e) {
    return null;
  }
  if (!prefs) return null;
  try {
    // loaded 标记与数据同写: 空年份(该年确实无数据)也视为已缓存, 否则每次启动都会重复请求
    const loaded: preferences.ValueType = PrefsMirror.resolve<boolean>(PREFS_NAME,
      cacheKey(year) + CACHE_LOADED_SUFFIX,
      prefs.getSync(cacheKey(year) + CACHE_LOADED_SUFFIX, false) as boolean, false);
    if (loaded !== true) return null;
    const json: preferences.ValueType = PrefsMirror.resolve<string>(PREFS_NAME, cacheKey(year),
      prefs.getSync(cacheKey(year), '') as string, '');
    if (typeof json !== 'string' || (json as string).length === 0) return null;
    return parseCachedEntries(json as string);
  } catch (e) {
    return null;
  }
}

function writeDiskCache(context: Context, year: number, entries: HolidayEntry[]): void {
  const items: string[] = [];
  for (const e of entries) {
    items.push(`{"date":${jsonStr(e.date)},"name":${jsonStr(e.name)},"type":${jsonStr(e.type)}}`);
  }
  PrefsMirror.set(PREFS_NAME, cacheKey(year), `[${items.join(',')}]`);
  PrefsMirror.set(PREFS_NAME, cacheKey(year) + CACHE_LOADED_SUFFIX, true);
  let prefs: preferences.Preferences | undefined;
  try {
    prefs = preferences.getPreferencesSync(context, { name: PREFS_NAME });
  } catch (e) {
    return;
  }
  if (!prefs) return;
  try {
    prefs.putSync(cacheKey(year), `[${items.join(',')}]`);
    prefs.putSync(cacheKey(year) + CACHE_LOADED_SUFFIX, true);
    persistPrefs(prefs, 'HolidayManager');
  } catch (e) {
    console.error('HolidayManager: writeDiskCache failed', e);
  }
}

function cacheKey(year: number): string {
  return CACHE_KEY_PREFIX + year;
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

// ─── 取数: 内存缓存 → 磁盘缓存 → 静态兜底(拉取失败时) → 网络 ────────────

/**
 * 获取某年全部原始网络条目(节假日+补班日, 带名称, 不含用户覆盖)。
 * 取数顺序: 内存缓存 → 磁盘缓存 → 网络; 网络失败且静态表覆盖该年 → 回退静态表。
 * 空列表 + [isYearFetchFailed] 为 true 表示网络失败而非"该年无数据"。
 */
export async function getYearEntries(context: Context, year: number): Promise<HolidayEntry[]> {
  const mem: HolidayEntry[] | undefined = entriesCache.get(year);
  const fallbackAt: number | undefined = staticFallbackAt.get(year);
  if (mem !== undefined &&
    (fallbackAt === undefined || Date.now() - fallbackAt < STATIC_FALLBACK_RETRY_MS)) {
    return mem;
  }
  const disk: HolidayEntry[] | null = diskCache(context, year);
  if (disk !== null) {
    entriesCache.set(year, disk);
    return disk;
  }
  // 离线时提醒与勿扰重排会逐日逐表调用, 刚失败过就直接按不可用返回
  const failedAt: number | undefined = yearFailedAt.get(year);
  if (failedAt !== undefined && monotonicMs() - failedAt < FAILURE_COOLDOWN_MS) {
    return [];
  }
  const entries: HolidayEntry[] = await fetchEntries(year);
  if (entries.length > 0 || !isYearFetchFailed(year)) {
    yearFailedAt.delete(year);
    // 成功(含空年份, loaded 标记保证空数据也算已缓存)才落盘; 网络失败不缓存失败态
    entriesCache.set(year, entries);
    staticFallbackAt.delete(year);
    writeDiskCache(context, year, entries);
    return entries;
  }
  // 网络失败 — 静态表兜底(进程内存缓存, 不落盘, 刷新仍可强制重拉)
  if (staticHolidayAvailableForYear(year)) {
    return useStaticFallback(year);
  }
  yearFailedAt.set(year, monotonicMs());
  return entries;
}

/**
 * 强制重新拉取某年条目(设置页"刷新"按钮用): 绕过内存+磁盘缓存。
 * 失败时回退旧缓存(含静态兜底), 与 Android refreshedEntries 同语义。
 */
export async function refreshYearEntries(context: Context, year: number): Promise<HolidayEntry[]> {
  const cached: HolidayEntry[] | undefined = entriesCache.get(year);
  const fromDisk: HolidayEntry[] | null = cached !== undefined ? cached : diskCache(context, year);
  const cachedEntries: HolidayEntry[] | null = fromDisk !== null ? fromDisk : (cached ?? null);
  if (cachedEntries !== null) entriesCache.set(year, cachedEntries);
  yearFetchFailed.delete(year);

  const fetched: HolidayEntry[] = await fetchEntries(year);
  if (!isYearFetchFailed(year)) {
    entriesCache.set(year, fetched);
    staticFallbackAt.delete(year);
    yearFailedAt.delete(year);
    writeDiskCache(context, year, fetched);
    return fetched;
  }
  if (cachedEntries !== null) return cachedEntries;
  if (staticHolidayAvailableForYear(year)) {
    return useStaticFallback(year);
  }
  return [];
}

/** 拉取并解析某年全部条目 — 对齐 Android fetchEntries (5s 超时, UA Sleepy/holiday) */
async function fetchEntries(year: number): Promise<HolidayEntry[]> {
  const request = http.createHttp();
  try {
    const response = await request.request(`${BASE_URL}${year}.json`, {
      method: http.RequestMethod.GET,
      header: { 'User-Agent': 'Sleepy/holiday' } as Record<string, string>,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: CONNECT_TIMEOUT_MS,
      readTimeout: READ_TIMEOUT_MS,
      usingCache: false
    });
    if (response.responseCode < 200 || response.responseCode > 299) {
      yearFetchFailed.set(year, true);
      return [];
    }
    const raw: Object = response.result;
    if (typeof raw !== 'string') {
      yearFetchFailed.set(year, true);
      return [];
    }
    const entries: HolidayEntry[] = parseEntries(raw);
    if (entries.length === 0 && (raw as string).indexOf('"dates"') < 0) {
      // 返回体异常(非预期结构)视为失败
      yearFetchFailed.set(year, true);
    } else {
      yearFetchFailed.delete(year);
    }
    return entries;
  } catch (e) {
    yearFetchFailed.set(year, true);
    return [];
  } finally {
    request.destroy();
  }
}

/** 解析 API JSON 为条目列表(纯函数) — 对齐 Android parseEntries */
export function parseEntries(json: string): HolidayEntry[] {
  const out: HolidayEntry[] = [];
  if (json.length === 0) return out;
  let root: Record<string, Object>;
  try {
    root = JSON.parse(json) as Record<string, Object>;
  } catch (e) {
    return out;
  }
  const dates: Object | undefined = root['dates'];
  if (dates === undefined || !Array.isArray(dates)) return out;
  return collectEntries(dates as Object[]);
}

/**
 * 解析磁盘缓存。落盘写的是裸数组, 不带接口返回体外层的 dates 字段;
 * 用接口解析器去读会得到空列表, 重启后整年的节假日就都没有了。
 */
export function parseCachedEntries(json: string): HolidayEntry[] {
  try {
    const root: Object = JSON.parse(json) as Object;
    return Array.isArray(root) ? collectEntries(root as Object[]) : parseEntries(json);
  } catch (e) {
    return [];
  }
}

function collectEntries(dates: Object[]): HolidayEntry[] {
  const out: HolidayEntry[] = [];
  for (const item of dates) {
    const obj: Record<string, Object> = item as Record<string, Object>;
    const date: string = (obj['date'] as string) || '';
    if (!validDateKey(date)) continue;
    out.push(new HolidayEntry(date, (obj['name'] as string) || '', (obj['type'] as string) || ''));
  }
  out.sort((a: HolidayEntry, b: HolidayEntry): number => {
    if (a.date < b.date) return -1;
    if (a.date > b.date) return 1;
    return 0;
  });
  return out;
}

function validDateKey(s: string): boolean {
  if (s.length !== 10) return false;
  for (let i = 0; i < s.length; i++) {
    const c: string = s.charAt(i);
    if (i === 4 || i === 7) {
      if (c !== '-') return false;
    } else if (c < '0' || c > '9') {
      return false;
    }
  }
  return true;
}

/** 预加载当前年和明年的节假日数据 — 对齐 Android HolidayManager.preload */
export async function preloadHolidayData(context: Context): Promise<void> {
  const year: number = new Date().getFullYear();
  await getYearEntries(context, year);
  await getYearEntries(context, year + 1);
}

// ═══ 段模型 — 对齐 Android HolidayRange.kt HolidayRangeOps ═══════════════
//
// 网络逐日条目 → 连续段(name+type 相同 + 日期连续), 与用户覆盖段按 sourceKey
// 挂接合并; REMOVED 型覆盖 = 用户删除段, 展示在"已删除"区块可恢复。
// 段类型复用 HolidayOverrideEntry(与 Android HolidayRange 同一 JSON 格式)。

function newSegmentId(): string {
  let out: string = '';
  for (let i = 0; i < 4; i++) {
    out += (Math.floor(Math.random() * 256)).toString(16).padStart(2, '0');
  }
  return out;
}

/** 新段 id — 4 随机字节 hex, 对齐 Android HolidayRangeOps.newId */
export function newHolidaySegmentId(): string {
  return newSegmentId();
}

/** 网络段键: "holiday:<start>"/"workday:<start>", 与 mergeSegments 命中规则一致 */
export function holidayNetworkKeyOf(type: string, start: string): string {
  return `${type === TYPE_TRANSFER_WORKDAY ? 'workday' : 'holiday'}:${start}`;
}

/** 网络逐日条目 → 连续段 — 对齐 Android aggregateSegments */
export function aggregateHolidaySegments(entries: HolidayEntry[]): HolidayOverrideEntry[] {
  const sorted: HolidayEntry[] = entries.slice().sort((a: HolidayEntry, b: HolidayEntry): number => {
    if (a.date < b.date) return -1;
    if (a.date > b.date) return 1;
    return 0;
  });
  const result: HolidayOverrideEntry[] = [];
  for (const e of sorted) {
    const last: HolidayOverrideEntry | undefined = result.length > 0 ? result[result.length - 1] : undefined;
    if (last !== undefined && last.name === e.name && last.type === e.type &&
      nextDayKey(last.end) === e.date) {
      last.end = e.date;
    } else {
      const seg: HolidayOverrideEntry = new HolidayOverrideEntry(newSegmentId(), e.name, e.date, e.date, e.type);
      result.push(seg);
    }
  }
  return result;
}

/** 合并结果: active=生效段, removed=被用户删除的网络段(展示在"已删除"区块) */
export class HolidayMergeResult {
  active: HolidayOverrideEntry[] = [];
  removed: HolidayOverrideEntry[] = [];
}

/**
 * 网络条目 + 用户覆盖段 → 合并 — 对齐 Android mergeSegments。
 * 按 overrides 顺序应用: sourceKey 命中网络段(sourceKey 为空的段) → 整段抹除;
 * 同 sourceKey 的先前用户段被后者替换。removed 型只在其 sourceKey 确实对应
 * 网络段时进入 removed 列表。
 */
export function mergeHolidaySegments(network: HolidayEntry[], overrides: HolidayOverrideEntry[]): HolidayMergeResult {
  const result: HolidayMergeResult = new HolidayMergeResult();
  const active: HolidayOverrideEntry[] = aggregateHolidaySegments(network);
  const networkKeys: Set<string> = new Set();
  for (const seg of active) {
    networkKeys.add(holidayNetworkKeyOf(seg.type, seg.start));
  }
  for (const ov of overrides) {
    const sk: string = ov.sourceKey;
    if (sk.length > 0) {
      for (let i = active.length - 1; i >= 0; i--) {
        const seg: HolidayOverrideEntry = active[i];
        const segKey: string = seg.sourceKey.length > 0 ? seg.sourceKey : holidayNetworkKeyOf(seg.type, seg.start);
        if (seg.sourceKey.length === 0 ? segKey === sk : (seg.sourceKey === sk && seg.id !== ov.id)) {
          active.splice(i, 1);
        }
      }
    }
    if (ov.type === HOLIDAY_OVERRIDE_REMOVED) {
      if (sk.length > 0 && networkKeys.has(sk)) {
        result.removed.push(ov);
      }
    } else {
      active.push(ov);
    }
  }
  result.active = active.sort((a: HolidayOverrideEntry, b: HolidayOverrideEntry): number => {
    if (a.start < b.start) return -1;
    if (a.start > b.start) return 1;
    return 0;
  });
  return result;
}

/** 展开段日期为逐日 "yyyy-MM-dd" 升序数组 */
export function expandSegmentDates(seg: HolidayOverrideEntry): string[] {
  const out: string[] = [];
  const startDate: Date = parseDay(seg.start);
  const endDate: Date = parseDay(seg.end);
  if (isNaN(startDate.getTime()) || isNaN(endDate.getTime())) return out;
  if (startDate.getTime() > endDate.getTime()) return out;
  const cur: Date = new Date(startDate.getFullYear(), startDate.getMonth(), startDate.getDate());
  while (cur.getTime() <= endDate.getTime()) {
    out.push(dateKeyOf(cur));
    cur.setDate(cur.getDate() + 1);
  }
  return out;
}

function parseDay(s: string): Date {
  const parts: string[] = s.split('-');
  if (parts.length !== 3) return new Date(NaN);
  return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
}

function dateKeyOf(d: Date): string {
  const m: string = String(d.getMonth() + 1).padStart(2, '0');
  const day: string = String(d.getDate()).padStart(2, '0');
  return `${d.getFullYear()}-${m}-${day}`;
}

function nextDayKey(dateKey: string): string {
  const d: Date = parseDay(dateKey);
  if (isNaN(d.getTime())) return dateKey;
  d.setDate(d.getDate() + 1);
  return dateKeyOf(d);
}


// ─── 提醒波次附加 (merge 双波次并档): 两级取数口与权威判定 ───────────────
// (reminder 波次 API: async 预热 + 同步 cache-only 快路径 + 权威可用性;
//  内部走上方同一 entriesCache/diskCache — 同文件同键, 两波次共用一份缓存)

/** 某年数据是否拉取失败 (合并说明: 与 isYearFetchFailed 同义, 提醒侧沿用旧名) */
export function yearDataAvailable(context: Context, year: number): boolean {
  const cached: HolidayEntry[] | undefined = entriesCache.get(year);
  if (cached !== undefined) {
    return true;
  }
  return diskCache(context, year) !== null || !isYearFetchFailed(year);
}

/** 预热某年数据(async 入口在同步判定前调用) — 预热后 peekYearEntries 与缓存读同值 */
export async function ensureYearLoaded(context: Context, years: number[]): Promise<void> {
  const tasks: Promise<HolidayEntry[]>[] = [];
  for (const year of years) {
    tasks.push(getYearEntries(context, year));
  }
  await Promise.all(tasks);
}

/** Cache-only 快路径 — 只读内存+磁盘, 不触发网络 */
export function peekYearEntries(context: Context, year: number): HolidayEntry[] {
  const cached: HolidayEntry[] | undefined = entriesCache.get(year);
  if (cached !== undefined) {
    return cached;
  }
  const disk: HolidayEntry[] | null = diskCache(context, year);
  if (disk !== null) {
    entriesCache.set(year, disk);
    return disk;
  }
  return [];
}

/** "yyyy-MM-dd" (提醒侧消费者共用) */
export function holidayManagerFormatDate(date: Date): string {
  const y: number = date.getFullYear();
  const m: string = String(date.getMonth() + 1).padStart(2, '0');
  const d: string = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

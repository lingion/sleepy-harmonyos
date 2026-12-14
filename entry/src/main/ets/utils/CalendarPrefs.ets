/**
 * CalendarPrefs — 系统日历导入的偏好读写
 *
 * Android 真源: util/AppPrefs.kt 里的
 *   getCalendarTargetId / setCalendarTargetId
 *   getCalendarImportRange / setCalendarImportRange
 *   isCalendarApplyTransfers / setCalendarApplyTransfers
 *   getCalendarReminderMinutes / setCalendarReminderMinutes
 *   isCalendarFirstAlarmEnabled / setCalendarFirstAlarmEnabled
 *   getCalendarFirstAlarmMinutes / setCalendarFirstAlarmMinutes
 *
 * 为什么单独一个文件:
 *   AppPrefs.ets 里已经定义了这些 KEY 常量(KEY_CALENDAR_TARGET_ID 等),
 *   但没有对应的 getter/setter 函数。为了不动 AppPrefs.ets(其他会话可能在改),
 *   这里直接读同一个 preferences 文件('sleepy_prefs')、同一批 key,
 *   行为与 Android 端完全一致(两端偏好数据互通)。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { CalendarImportRange, calendarRangeFromName, calendarRangeToName } from './SystemCalendarManager';
import { PrefsMirror } from './PrefsMirror';

const FILE: string = 'sleepy_prefs';

// ─── Key 常量 — 与 AppPrefs.ets 保持一致 ────────────────────
export const KEY_CALENDAR_TARGET_ID: string = 'calendar_import_target_id';
export const KEY_CALENDAR_IMPORT_RANGE: string = 'calendar_import_range';
export const KEY_CALENDAR_APPLY_TRANSFERS: string = 'calendar_import_apply_transfers';
export const KEY_CALENDAR_REMINDER_MINUTES: string = 'calendar_import_reminder_minutes';
export const KEY_CALENDAR_FIRST_ALARM: string = 'calendar_import_first_alarm';
export const KEY_CALENDAR_FIRST_ALARM_MINUTES: string = 'calendar_import_first_alarm_minutes';

// ─── 内部 ────────────────────────────────────────────────────

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: FILE });
  } catch (e) {
    console.error('CalendarPrefs: getPreferencesSync failed', e);
    return undefined;
  }
}

function readPref(context: Context, key: string, fallback: preferences.ValueType): preferences.ValueType {
  const prefs: preferences.Preferences | undefined = getPrefs(context);
  if (prefs) {
    try {
      const value: preferences.ValueType = prefs.getSync(key, fallback);
      const resolved: preferences.ValueType = value === null || value === undefined ? fallback : value;
      return PrefsMirror.resolve<preferences.ValueType>(FILE, key, resolved, fallback);
    } catch (e) {
      console.error('CalendarPrefs: readPref failed', e, key);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(FILE, key);
  return mirrored !== undefined ? mirrored : fallback;
}

function writePref(context: Context, key: string, value: preferences.ValueType): void {
  PrefsMirror.set(FILE, key, value);
  const prefs: preferences.Preferences | undefined = getPrefs(context);
  if (!prefs) return;
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (e) {
    console.error('CalendarPrefs: writePref failed', e, key);
  }
}

// ─── 公开 API ───────────────────────────────────────────────

/** 目标日历 id — 对齐 Android getCalendarTargetId(默认 -1) */
export function getCalendarTargetId(context: Context): number {
  return readPref(context, KEY_CALENDAR_TARGET_ID, -1) as number;
}

/** 写目标日历 id — 对齐 Android setCalendarTargetId */
export function setCalendarTargetId(context: Context, id: number): void {
  writePref(context, KEY_CALENDAR_TARGET_ID, id);
}

/** 导入范围 — 对齐 Android getCalendarImportRange(默认 NEXT_WEEK) */
export function getCalendarImportRange(context: Context): CalendarImportRange {
  const raw: string = readPref(context, KEY_CALENDAR_IMPORT_RANGE, 'NEXT_WEEK') as string;
  return calendarRangeFromName(raw);
}

/** 写导入范围 — 对齐 Android setCalendarImportRange */
export function setCalendarImportRange(context: Context, range: CalendarImportRange): void {
  writePref(context, KEY_CALENDAR_IMPORT_RANGE, calendarRangeToName(range));
}

/** 是否应用调课 — 对齐 Android isCalendarApplyTransfers(默认 true) */
export function isCalendarApplyTransfers(context: Context): boolean {
  return readPref(context, KEY_CALENDAR_APPLY_TRANSFERS, true) as boolean;
}

/** 写是否应用调课 — 对齐 Android setCalendarApplyTransfers */
export function setCalendarApplyTransfers(context: Context, enabled: boolean): void {
  writePref(context, KEY_CALENDAR_APPLY_TRANSFERS, enabled);
}

/**
 * 普通提醒提前分钟数 — 对齐 Android getCalendarReminderMinutes。
 *
 * Android: null 表示不加提醒(写入 -1)。
 * 这里保持同样的语义: 返回 null = 不加普通提醒。
 */
export function getCalendarReminderMinutes(context: Context): number | null {
  const raw: number = readPref(context, KEY_CALENDAR_REMINDER_MINUTES, 15) as number;
  return raw >= 0 ? raw : null;
}

/**
 * 写普通提醒提前分钟数 — 对齐 Android setCalendarReminderMinutes。
 * null → 写 -1(= 不加提醒)。
 */
export function setCalendarReminderMinutes(context: Context, minutes: number | null): void {
  const value: number = minutes === null ? -1 : Math.min(999, Math.max(0, Math.floor(minutes)));
  writePref(context, KEY_CALENDAR_REMINDER_MINUTES, value);
}

/** 第 1 节闹钟是否启用 — 对齐 Android isCalendarFirstAlarmEnabled(默认 false) */
export function isCalendarFirstAlarmEnabled(context: Context): boolean {
  return readPref(context, KEY_CALENDAR_FIRST_ALARM, false) as boolean;
}

/** 写第 1 节闹钟开关 — 对齐 Android setCalendarFirstAlarmEnabled */
export function setCalendarFirstAlarmEnabled(context: Context, enabled: boolean): void {
  writePref(context, KEY_CALENDAR_FIRST_ALARM, enabled);
}

/** 第 1 节闹钟提前分钟数 — 对齐 Android getCalendarFirstAlarmMinutes(默认 60) */
export function getCalendarFirstAlarmMinutes(context: Context): number {
  const raw: number = readPref(context, KEY_CALENDAR_FIRST_ALARM_MINUTES, 60) as number;
  return Math.min(999, Math.max(0, Math.floor(raw)));
}

/** 写第 1 节闹钟提前分钟数 — 对齐 Android setCalendarFirstAlarmMinutes */
export function setCalendarFirstAlarmMinutes(context: Context, minutes: number): void {
  writePref(context, KEY_CALENDAR_FIRST_ALARM_MINUTES, Math.min(999, Math.max(0, Math.floor(minutes))));
}


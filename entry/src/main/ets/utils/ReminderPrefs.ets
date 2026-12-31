/**
 * ReminderPrefs — 明日预告提醒的偏好访问口
 *
 * 对齐 Android 真源:
 *   app/src/main/java/com/lingion/sleepy/util/AppPrefs.kt (第 59-60 行常量,
 *   第 264-278 行 isTomorrowReminderEnabled / setTomorrowReminderEnabled /
 *   getTomorrowReminderTime / setTomorrowReminderTime)
 *
 * 为什么单独放一个文件:
 *   AppPrefs.ets 此刻正被另一个代理改动(课程别名那块), 本次不碰它。
 *   但「明日预告」开关必须真的读写偏好, 所以这里先落一份等价实现:
 *     - 键名直接复用 AppPrefs.ets 已导出的常量
 *       (KEY_TOMORROW_REMINDER_ENABLED / KEY_TOMORROW_REMINDER_TIME)
 *     - 默认值直接复用 AppPrefs.ets 已导出的常量
 *       (DEFAULT_TOMORROW_REMINDER_ENABLED / DEFAULT_TOMORROW_REMINDER_TIME)
 *     - 读写走同一个 preferences 文件名 'sleepy_prefs'
 *   因此本文件写入的值, 与之后 AppPrefs.ets 补上的同名函数写入的值完全互通
 *   (同一偏好文件 + 同一键名)。AppPrefs.ets 补齐后, 调用方改成从
 *   '../utils/AppPrefs' 引入即可, 本文件可随之删除。
 *
 * 与 Android 的差异:
 *   Android 用 SharedPreferences 的 edit().putXxx().apply();
 *   鸿蒙用 @ohos.data.preferences 的 putSync + flush(对齐 AppPrefs.ets 既有写法)。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import {
  KEY_TOMORROW_REMINDER_ENABLED,
  KEY_TOMORROW_REMINDER_TIME,
  DEFAULT_TOMORROW_REMINDER_ENABLED,
  DEFAULT_TOMORROW_REMINDER_TIME,
  KEY_TODAY_REMINDER_ENABLED,
  DEFAULT_TODAY_REMINDER_ENABLED,
  prefsContextOrNull
} from './AppPrefs';
import { PrefsMirror } from './PrefsMirror';

/** 偏好文件名 — 必须与 AppPrefs.ets 的 FILE 一致, 否则两端写不到同一份数据 */
const PREFS_FILE: string = 'sleepy_prefs';

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: PREFS_FILE });
  } catch (e) {
    console.error('ReminderPrefs: getPreferencesSync failed', e);
    return undefined;
  }
}

function readPref<T>(context: Context, key: string, fallback: T): T {
  const prefs = getPrefs(context);
  if (prefs) {
    try {
      const value = prefs.getSync(key, fallback as preferences.ValueType);
      return PrefsMirror.resolve<T>(PREFS_FILE, key, (value as T) ?? fallback, fallback);
    } catch (e) {
      console.error('ReminderPrefs: readPref failed', key);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(PREFS_FILE, key);
  return mirrored !== undefined ? (mirrored as T) : fallback;
}

function writePref(context: Context, key: string, value: preferences.ValueType): void {
  PrefsMirror.set(PREFS_FILE, key, value);
  const prefs = getPrefs(context);
  if (!prefs) return;
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (e) {
    console.error('ReminderPrefs: writePref failed', key);
  }
}

/**
 * 明日预告总开关 — 对齐 Android AppPrefs.isTomorrowReminderEnabled(ctx)。
 * 默认关闭(Android DEFAULT_TOMORROW_REMINDER_ENABLED = false):
 * 老用户不会因为升级就多出一条新通知。
 */
export function isTomorrowReminderEnabled(context: Context): boolean {
  return readPref(context, KEY_TOMORROW_REMINDER_ENABLED, DEFAULT_TOMORROW_REMINDER_ENABLED);
}

/** 用户是否已把每日摘要改由系统日历提醒; 鸿蒙独有, 默认关闭 */
const KEY_SUMMARY_VIA_CALENDAR: string = 'summary_via_calendar';

export function isSummaryViaCalendar(context: Context): boolean {
  return readPref(context, KEY_SUMMARY_VIA_CALENDAR, false);
}

export function setSummaryViaCalendar(context: Context, enabled: boolean): void {
  writePref(context, KEY_SUMMARY_VIA_CALENDAR, enabled);
}

/** 写明日预告开关 — 对齐 Android AppPrefs.setTomorrowReminderEnabled(ctx, enabled) */
export function setTomorrowReminderEnabled(context: Context, enabled: boolean): void {
  writePref(context, KEY_TOMORROW_REMINDER_ENABLED, enabled);
}

/**
 * 明日预告时间 "HH:mm" — 对齐 Android AppPrefs.getTomorrowReminderTime(ctx)。
 * 默认 "22:00"(前一天晚上推送明日摘要)。
 */
export function getTomorrowReminderTime(context: Context): string {
  const raw: string = readPref(context, KEY_TOMORROW_REMINDER_TIME, DEFAULT_TOMORROW_REMINDER_TIME);
  return raw && raw !== '' ? raw : DEFAULT_TOMORROW_REMINDER_TIME;
}

/** 写明日预告时间 — 对齐 Android AppPrefs.setTomorrowReminderTime(ctx, time) */
export function setTomorrowReminderTime(context: Context, time: string): void {
  writePref(context, KEY_TOMORROW_REMINDER_TIME, time);
}

/**
 * 今日摘要开关 — 对齐 Android AppPrefs.isTodayReminderEnabled(ctx)。
 * 默认开(Android DEFAULT_TODAY_REMINDER_ENABLED = true): 保持既有每日提醒行为不变。
 */
export function isTodayReminderEnabled(context: Context): boolean {
  return readPref(context, KEY_TODAY_REMINDER_ENABLED, DEFAULT_TODAY_REMINDER_ENABLED);
}

/** 写今日摘要开关 — 对齐 Android AppPrefs.setTodayReminderEnabled(ctx, enabled) */
export function setTodayReminderEnabled(context: Context, enabled: boolean): void {
  writePref(context, KEY_TODAY_REMINDER_ENABLED, enabled);
}

/**
 * 无 context 版包装 — 与 AppPrefs.ets 里 AppPrefs 静态方法的写法同款。
 * 优先用 AppPrefs.init 存进来的页面 context, 取不到则退回 AbilityDelegator 的 app context。
 */
export class ReminderPrefs {
  static isTomorrowReminderEnabled(): boolean {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) return DEFAULT_TOMORROW_REMINDER_ENABLED;
    return isTomorrowReminderEnabled(ctx);
  }

  static setTomorrowReminderEnabled(enabled: boolean): void {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) {
      console.error('ReminderPrefs: 无可用 context, 明日预告开关未写入');
      return;
    }
    setTomorrowReminderEnabled(ctx, enabled);
  }

  static getTomorrowReminderTime(): string {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) return DEFAULT_TOMORROW_REMINDER_TIME;
    return getTomorrowReminderTime(ctx);
  }

  static setTomorrowReminderTime(time: string): void {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) {
      console.error('ReminderPrefs: 无可用 context, 明日预告时间未写入');
      return;
    }
    setTomorrowReminderTime(ctx, time);
  }

  static isTodayReminderEnabled(): boolean {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) return DEFAULT_TODAY_REMINDER_ENABLED;
    return isTodayReminderEnabled(ctx);
  }

  static setTodayReminderEnabled(enabled: boolean): void {
    const ctx: Context | null = prefsContextOrNull();
    if (ctx === null) {
      console.error('ReminderPrefs: 无可用 context, 今日摘要开关未写入');
      return;
    }
    setTodayReminderEnabled(ctx, enabled);
  }
}

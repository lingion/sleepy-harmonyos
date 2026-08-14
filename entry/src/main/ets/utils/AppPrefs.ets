/**
 * App-level lightweight preferences — avoiding DataStore dependency.
 * Uses @ohos.data.preferences (verified against SDK .d.ts).
 * Rewritten from Kotlin AppPrefs.kt for ArkTS.
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { KEY_DEFAULT } from '../theme/ThemePresets';

const FILE = 'sleepy_prefs';

// ─── Key constants ────────────────────────────────────────

export const KEY_DARK = 'dark_mode';
export const KEY_REMINDER = 'reminder_master';       // master toggle (default false)
export const KEY_DAILY_ENABLED = 'daily_reminder';   // daily sub-toggle (default true)
export const KEY_DAILY_TIME = 'daily_reminder_time'; // "HH:mm" default "07:00"
export const KEY_BEFORE_CLASS_ENABLED = 'before_class_enabled';       // bool default false
export const KEY_BEFORE_CLASS_MINUTES = 'before_class_minutes';       // int default 10
export const KEY_THEME = 'theme_key';
export const KEY_LANG = 'language';
export const KEY_BEFORE_CLASS_BANNER = 'before_class_banner';         // bool default true
export const KEY_BEFORE_CLASS_FLUID = 'before_class_fluid';           // bool default false
export const KEY_BEFORE_CLASS_FLUID_PRIMARY = 'before_class_fluid_primary'; // name/time/room
export const KEY_BEFORE_CLASS_FLUID_FIELDS = 'before_class_fluid_fields'; // "name,time,room,teacher"
export const KEY_DISPLAY_MODE = 'display_mode'; // "node" or "time"
export const KEY_SHOW_DATE = 'show_date';       // boolean
export const KEY_VISIBLE_DAYS = 'visible_days'; // "1,2,3,4,5,6,7"
export const KEY_VERT_PUNCT = 'vert_punct_replace'; // bool: 全角→半角标点压缩
export const KEY_WIDGET_COLORLESS = 'widget_colorless'; // bool: 小组件不染色
export const KEY_WIDGET_SEPARATOR = 'widget_separator'; // bool: 小组件显示分隔线

// ─── Internal helpers ─────────────────────────────────────

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: FILE });
  } catch (_) {
    console.error('AppPrefs: getPreferencesSync failed', _);
    return undefined;
  }
}

function readPref<T>(context: Context, key: string, fallback: T): T {
  const prefs = getPrefs(context);
  if (!prefs) return fallback;
  try {
    const value = prefs.getSync(key, fallback as preferences.ValueType);
    return (value as T) ?? fallback;
  } catch (_) {
    console.error('AppPrefs: readPref failed', _, key);
    return fallback;
  }
}

function writePref(context: Context, key: string, value: preferences.ValueType): void {
  const prefs = getPrefs(context);
  if (!prefs) return;
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (_) {
    console.error('AppPrefs: writePref failed', _, key);
    // Preview/mock environments can expose an incomplete Preferences implementation.
  }
}

export function isDarkMode(context: Context): boolean { return readPref(context, KEY_DARK, false); }
export function setDarkMode(context: Context, v: boolean): void { writePref(context, KEY_DARK, v); }

// ─── Theme ─────────────────────────────────────────────────
export function getThemeKey(context: Context): string { return readPref(context, KEY_THEME, KEY_DEFAULT) || KEY_DEFAULT; }
export function setThemeKey(context: Context, key: string): void { writePref(context, KEY_THEME, key); }

// ─── Reminder ──────────────────────────────────────────────
export function isReminderEnabled(context: Context): boolean { return readPref(context, KEY_REMINDER, false); }
export function setReminderEnabled(context: Context, v: boolean): void { writePref(context, KEY_REMINDER, v); }
export function isDailyReminderEnabled(context: Context): boolean { return readPref(context, KEY_DAILY_ENABLED, true); }
export function setDailyReminderEnabled(context: Context, v: boolean): void { writePref(context, KEY_DAILY_ENABLED, v); }
export function getDailyReminderTime(context: Context): string { return readPref(context, KEY_DAILY_TIME, '07:00') || '07:00'; }
export function setDailyReminderTime(context: Context, time: string): void { writePref(context, KEY_DAILY_TIME, time); }
export function isBeforeClassEnabled(context: Context): boolean { return readPref(context, KEY_BEFORE_CLASS_ENABLED, false); }
export function setBeforeClassEnabled(context: Context, v: boolean): void { writePref(context, KEY_BEFORE_CLASS_ENABLED, v); }
export function getBeforeClassMinutes(context: Context): number { return readPref(context, KEY_BEFORE_CLASS_MINUTES, 10); }
export function setBeforeClassMinutes(context: Context, minutes: number): void { writePref(context, KEY_BEFORE_CLASS_MINUTES, minutes); }

export function isBeforeClassBannerEnabled(context: Context): boolean { return readPref(context, KEY_BEFORE_CLASS_BANNER, true); }
export function setBeforeClassBannerEnabled(context: Context, v: boolean): void { writePref(context, KEY_BEFORE_CLASS_BANNER, v); }
export function isBeforeClassFluidEnabled(context: Context): boolean { return readPref(context, KEY_BEFORE_CLASS_FLUID, false); }
export function setBeforeClassFluidEnabled(context: Context, v: boolean): void { writePref(context, KEY_BEFORE_CLASS_FLUID, v); }
export function getBeforeClassFluidPrimary(context: Context): string { return readPref(context, KEY_BEFORE_CLASS_FLUID_PRIMARY, 'room') || 'room'; }
export function setBeforeClassFluidPrimary(context: Context, value: string): void { writePref(context, KEY_BEFORE_CLASS_FLUID_PRIMARY, value); }
/** Android getBeforeClassFluidFields — 逗号分隔多字段,默认全选 */
export function getBeforeClassFluidFields(context: Context): string[] {
  const raw: string = readPref(context, KEY_BEFORE_CLASS_FLUID_FIELDS, 'name,time,room,teacher')
    || 'name,time,room,teacher';
  return raw.split(',').filter((s: string): boolean => s !== '');
}
export function setBeforeClassFluidFields(context: Context, fields: string[]): void {
  writePref(context, KEY_BEFORE_CLASS_FLUID_FIELDS, fields.join(','));
}

// ─── Language ──────────────────────────────────────────────
export function getLanguage(context: Context): string { return readPref(context, KEY_LANG, 'zh-CN') || 'zh-CN'; }
export function setLanguage(context: Context, lang: string): void { writePref(context, KEY_LANG, lang); }

// ─── Display mode ───────────────────────────────────────────
export function getDisplayMode(context: Context): string { return readPref(context, KEY_DISPLAY_MODE, 'node') || 'node'; }
export function setDisplayMode(context: Context, mode: string): void { writePref(context, KEY_DISPLAY_MODE, mode); }

// ─── Grid show date ────────────────────────────────────────
export function isShowDate(context: Context): boolean { return readPref(context, KEY_SHOW_DATE, false); }
export function setShowDate(context: Context, v: boolean): void { writePref(context, KEY_SHOW_DATE, v); }

// ─── Visible days ──────────────────────────────────────────
export function getVisibleDays(context: Context): Set<number> {
  const raw = readPref(context, KEY_VISIBLE_DAYS, '1,2,3,4,5,6,7');
  const set = new Set<number>();
  for (const s of raw.split(',')) { const n = parseInt(s.trim()); if (!isNaN(n)) set.add(n); }
  return set;
}
export function setVisibleDays(context: Context, days: Set<number>): void {
  writePref(context, KEY_VISIBLE_DAYS, Array.from(days).sort((a, b) => a - b).join(','));
}

// ─── Vertical punctuation replace ──────────────────────────
export function isVertPunctReplace(context: Context): boolean { return readPref(context, KEY_VERT_PUNCT, false); }
export function setVertPunctReplace(context: Context, v: boolean): void { writePref(context, KEY_VERT_PUNCT, v); }

// ─── Widget options ────────────────────────────────────────
export function isWidgetColorless(context: Context): boolean { return readPref(context, KEY_WIDGET_COLORLESS, false); }
export function setWidgetColorless(context: Context, v: boolean): void { writePref(context, KEY_WIDGET_COLORLESS, v); }
export function isWidgetSeparator(context: Context): boolean { return readPref(context, KEY_WIDGET_SEPARATOR, false); }
export function setWidgetSeparator(context: Context, v: boolean): void { writePref(context, KEY_WIDGET_SEPARATOR, v); }

// ─── Preference change listener ────────────────────────────

/**
 * Registers a listener for preference changes.
 * Returns an unsubscribe function. Useful as a lightweight replacement for Kotlin Flow.
 */
export class AppPrefs {
  private static context: Context | null = null;
  static async init(context: Context): Promise<void> { AppPrefs.context = context; }
  private static ctx(): Context { if (AppPrefs.context === null) throw new Error('AppPrefs not initialized'); return AppPrefs.context; }
  static isDarkMode(): boolean { return isDarkMode(AppPrefs.ctx()); }
  static setDarkMode(v: boolean): void { setDarkMode(AppPrefs.ctx(), v); }
  static getThemeKey(): string { return getThemeKey(AppPrefs.ctx()); }
  static setThemeKey(k: string): void { setThemeKey(AppPrefs.ctx(), k); }
  static isReminderEnabled(): boolean { return isReminderEnabled(AppPrefs.ctx()); }
  static setReminderEnabled(v: boolean): void { setReminderEnabled(AppPrefs.ctx(), v); }
  static isDailyReminderEnabled(): boolean { return isDailyReminderEnabled(AppPrefs.ctx()); }
  static setDailyReminderEnabled(v: boolean): void { setDailyReminderEnabled(AppPrefs.ctx(), v); }
  static getDailyReminderTime(): string { return getDailyReminderTime(AppPrefs.ctx()); }
  static setDailyReminderTime(v: string): void { setDailyReminderTime(AppPrefs.ctx(), v); }
  static isBeforeClassEnabled(): boolean { return isBeforeClassEnabled(AppPrefs.ctx()); }
  static setBeforeClassEnabled(v: boolean): void { setBeforeClassEnabled(AppPrefs.ctx(), v); }
  static getBeforeClassMinutes(): number { return getBeforeClassMinutes(AppPrefs.ctx()); }
  static setBeforeClassMinutes(v: number): void { setBeforeClassMinutes(AppPrefs.ctx(), v); }
  static isBeforeClassBannerEnabled(): boolean { return isBeforeClassBannerEnabled(AppPrefs.ctx()); }
  static setBeforeClassBannerEnabled(v: boolean): void { setBeforeClassBannerEnabled(AppPrefs.ctx(), v); }
  static isBeforeClassFluidEnabled(): boolean { return isBeforeClassFluidEnabled(AppPrefs.ctx()); }
  static setBeforeClassFluidEnabled(v: boolean): void { setBeforeClassFluidEnabled(AppPrefs.ctx(), v); }
  static getBeforeClassFluidPrimary(): string { return getBeforeClassFluidPrimary(AppPrefs.ctx()); }
  static setBeforeClassFluidPrimary(v: string): void { setBeforeClassFluidPrimary(AppPrefs.ctx(), v); }
  static getBeforeClassFluidFields(): string[] { return getBeforeClassFluidFields(AppPrefs.ctx()); }
  static setBeforeClassFluidFields(v: string[]): void { setBeforeClassFluidFields(AppPrefs.ctx(), v); }
  static getLanguage(): string { return getLanguage(AppPrefs.ctx()); }
  static setLanguage(v: string): void { setLanguage(AppPrefs.ctx(), v); }
  static getDisplayMode(): string { return getDisplayMode(AppPrefs.ctx()); }
  static setDisplayMode(v: string): void { setDisplayMode(AppPrefs.ctx(), v); }
  static isShowDate(): boolean { return isShowDate(AppPrefs.ctx()); }
  static setShowDate(v: boolean): void { setShowDate(AppPrefs.ctx(), v); }
  static getVisibleDays(): Set<number> { return getVisibleDays(AppPrefs.ctx()); }
  static setVisibleDays(v: Set<number>): void { setVisibleDays(AppPrefs.ctx(), v); }
  static isVertPunctReplace(): boolean { return isVertPunctReplace(AppPrefs.ctx()); }
  static setVertPunctReplace(v: boolean): void { setVertPunctReplace(AppPrefs.ctx(), v); }
  static isWidgetColorless(): boolean { return isWidgetColorless(AppPrefs.ctx()); }
  static setWidgetColorless(v: boolean): void { setWidgetColorless(AppPrefs.ctx(), v); }
  static isWidgetSeparator(): boolean { return isWidgetSeparator(AppPrefs.ctx()); }
  static setWidgetSeparator(v: boolean): void { setWidgetSeparator(AppPrefs.ctx(), v); }
}
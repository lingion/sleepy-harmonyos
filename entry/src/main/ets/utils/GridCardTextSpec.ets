/**
 * GridCardTextSpec — 网格卡片文字(课程名/副信息)的外观设置, 纯数据 + 偏好读写层。
 *
 * 1:1 移植安卓 util/GridCardTextSpec.kt(数据) + util/AppPrefs.kt「===== 网格卡片文字 =====」段(读写)。
 * 键常量与读写函数都放本文件 (不改 AppPrefs.ets, 沿 PeriodHeaderFormatter.ets 既有分工模式)。
 */

import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { PrefsMirror } from './PrefsMirror';

// ─── 纯数据 (Android util/GridCardTextSpec.kt) ──────────────

/** 网格卡片里一段文字的外观。 */
export class GridTextSpec {
  /** 字号系数, 叠加在网格整体缩放之上 */
  scale: number;
  /** 最多显示几行, 超出以省略号收尾 */
  maxLines: number;
  /** 水平位置, 0 = 贴左, 0.5 = 居中, 1 = 贴右 */
  x: number;
  /** 垂直位置, 0 = 贴顶, 0.5 = 居中, 1 = 贴底 */
  y: number;

  constructor(scale: number, maxLines: number, x: number, y: number) {
    this.scale = scale;
    this.maxLines = maxLines;
    this.x = x;
    this.y = y;
  }
}

/** 课程名默认: 字号不变, 最多 6 行, 水平垂直都居中 — 与引入该设置前的固定样式一致。 */
export function defaultGridNameTextSpec(): GridTextSpec {
  return new GridTextSpec(1, 6, 0.5, 0.5);
}

/** 副信息默认: 字号不变, 最多 2 行, 水平居中, 垂直贴底 — 与引入该设置前的固定样式一致。 */
export function defaultGridSubTextSpec(): GridTextSpec {
  return new GridTextSpec(1, 2, 0.5, 1);
}

export function equalsGridTextSpec(a: GridTextSpec, b: GridTextSpec): boolean {
  return a.scale === b.scale && a.maxLines === b.maxLines && a.x === b.x && a.y === b.y;
}

/** 字号系数的合法范围。 */
export const GRID_CARD_TEXT_SCALE_RANGE_MIN: number = 0.7;
export const GRID_CARD_TEXT_SCALE_RANGE_MAX: number = 1.6;
/** 课程名/副信息最多行数的合法范围。 */
export const GRID_NAME_LINES_RANGE_MIN: number = 1;
export const GRID_NAME_LINES_RANGE_MAX: number = 10;
export const GRID_SUB_LINES_RANGE_MIN: number = 1;
export const GRID_SUB_LINES_RANGE_MAX: number = 6;

function clampNum(value: number, min: number, max: number): number {
  return Math.min(Math.max(value, min), max);
}

function clampInt(value: number, min: number, max: number): number {
  return Math.min(Math.max(Math.round(value), min), max);
}

/** 按字段合法范围收口; [minLines]/[maxLines] 由调用方传入(课程名与副信息的行数范围不同)。 */
export function coercedGridTextSpec(spec: GridTextSpec, minLines: number, maxLines: number): GridTextSpec {
  return new GridTextSpec(
    clampNum(spec.scale, GRID_CARD_TEXT_SCALE_RANGE_MIN, GRID_CARD_TEXT_SCALE_RANGE_MAX),
    clampInt(spec.maxLines, minLines, maxLines),
    clampNum(spec.x, 0, 1),
    clampNum(spec.y, 0, 1),
  );
}

/** 网格卡片两段文字的外观: 课程名与副信息(教室或教师)。默认值即改动前的固定样式。 */
export class GridCardTextSpec {
  name: GridTextSpec;
  sub: GridTextSpec;

  constructor(name: GridTextSpec, sub: GridTextSpec) {
    this.name = name;
    this.sub = sub;
  }
}

export function defaultGridCardTextSpec(): GridCardTextSpec {
  return new GridCardTextSpec(defaultGridNameTextSpec(), defaultGridSubTextSpec());
}

export function equalsGridCardTextSpec(a: GridCardTextSpec, b: GridCardTextSpec): boolean {
  return equalsGridTextSpec(a.name, b.name) && equalsGridTextSpec(a.sub, b.sub);
}

export function coercedGridCardTextSpec(spec: GridCardTextSpec): GridCardTextSpec {
  return new GridCardTextSpec(
    coercedGridTextSpec(spec.name, GRID_NAME_LINES_RANGE_MIN, GRID_NAME_LINES_RANGE_MAX),
    coercedGridTextSpec(spec.sub, GRID_SUB_LINES_RANGE_MIN, GRID_SUB_LINES_RANGE_MAX),
  );
}

// ─── grid_name_* 与 grid_sub_* 八键的读写层 (对齐 Android AppPrefs.kt「===== 网格卡片文字 =====」段) ──
// 键名/默认值与 Android AppPrefs.kt 逐项对齐 (KEY_GRID_NAME_* / KEY_GRID_SUB_*)。

export const KEY_GRID_NAME_TEXT_SCALE: string = 'grid_name_text_scale';
export const KEY_GRID_NAME_MAX_LINES: string = 'grid_name_max_lines';
export const KEY_GRID_NAME_POS_X: string = 'grid_name_pos_x';
export const KEY_GRID_NAME_POS_Y: string = 'grid_name_pos_y';
export const KEY_GRID_SUB_TEXT_SCALE: string = 'grid_sub_text_scale';
export const KEY_GRID_SUB_MAX_LINES: string = 'grid_sub_max_lines';
export const KEY_GRID_SUB_POS_X: string = 'grid_sub_pos_x';
export const KEY_GRID_SUB_POS_Y: string = 'grid_sub_pos_y';

/** AppStorage 广播键 — 八键一次写入只广播这一个版本号, 渲染层 @StorageProp 订阅它后重新取整份 spec。 */
export const STORAGE_KEY_GRID_CARD_TEXT_VERSION: string = 'sleepy_grid_card_text_version';

const PREFS_FILE: string = 'sleepy_prefs';

function getPrefs(context: Context): preferences.Preferences | undefined {
  try {
    return preferences.getPreferencesSync(context, { name: PREFS_FILE });
  } catch (e) {
    console.error('GridCardTextSpec: getPreferencesSync failed', e);
    return undefined;
  }
}

function readPref<T>(context: Context, key: string, fallback: T): T {
  const prefs: preferences.Preferences | undefined = getPrefs(context);
  if (prefs) {
    try {
      const value: preferences.ValueType = prefs.getSync(key, fallback as preferences.ValueType);
      return PrefsMirror.resolve<T>(PREFS_FILE, key, (value as T) ?? fallback, fallback);
    } catch (e) {
      console.error('GridCardTextSpec: readPref failed', e, key);
    }
  }
  const mirrored: preferences.ValueType | undefined = PrefsMirror.get(PREFS_FILE, key);
  return mirrored !== undefined ? (mirrored as T) : fallback;
}

function writePref(context: Context, key: string, value: preferences.ValueType): void {
  PrefsMirror.set(PREFS_FILE, key, value);
  const prefs: preferences.Preferences | undefined = getPrefs(context);
  if (!prefs) {
    return;
  }
  try {
    prefs.putSync(key, value);
    prefs.flush();
  } catch (e) {
    console.error('GridCardTextSpec: writePref failed', e, key);
  }
}

/** 课程名与副信息的全部文字设置; 未设置的项取默认值, 与引入该设置前的外观一致。对齐 Android AppPrefs.kt getGridCardText。 */
export function getGridCardText(context: Context): GridCardTextSpec {
  const d: GridCardTextSpec = defaultGridCardTextSpec();
  const name: GridTextSpec = coercedGridTextSpec(
    new GridTextSpec(
      readPref<number>(context, KEY_GRID_NAME_TEXT_SCALE, d.name.scale),
      readPref<number>(context, KEY_GRID_NAME_MAX_LINES, d.name.maxLines),
      readPref<number>(context, KEY_GRID_NAME_POS_X, d.name.x),
      readPref<number>(context, KEY_GRID_NAME_POS_Y, d.name.y),
    ),
    GRID_NAME_LINES_RANGE_MIN, GRID_NAME_LINES_RANGE_MAX,
  );
  const sub: GridTextSpec = coercedGridTextSpec(
    new GridTextSpec(
      readPref<number>(context, KEY_GRID_SUB_TEXT_SCALE, d.sub.scale),
      readPref<number>(context, KEY_GRID_SUB_MAX_LINES, d.sub.maxLines),
      readPref<number>(context, KEY_GRID_SUB_POS_X, d.sub.x),
      readPref<number>(context, KEY_GRID_SUB_POS_Y, d.sub.y),
    ),
    GRID_SUB_LINES_RANGE_MIN, GRID_SUB_LINES_RANGE_MAX,
  );
  return new GridCardTextSpec(name, sub);
}

/** setGridCardText — 八个键一次写入, 只广播一次版本号 (对齐 Android AppPrefs.kt setGridCardText 注释: 只通知一次)。 */
export function setGridCardText(context: Context, value: GridCardTextSpec): void {
  const coerced: GridCardTextSpec = coercedGridCardTextSpec(value);
  writePref(context, KEY_GRID_NAME_TEXT_SCALE, coerced.name.scale);
  writePref(context, KEY_GRID_NAME_MAX_LINES, coerced.name.maxLines);
  writePref(context, KEY_GRID_NAME_POS_X, coerced.name.x);
  writePref(context, KEY_GRID_NAME_POS_Y, coerced.name.y);
  writePref(context, KEY_GRID_SUB_TEXT_SCALE, coerced.sub.scale);
  writePref(context, KEY_GRID_SUB_MAX_LINES, coerced.sub.maxLines);
  writePref(context, KEY_GRID_SUB_POS_X, coerced.sub.x);
  writePref(context, KEY_GRID_SUB_POS_Y, coerced.sub.y);
  const next: number = (AppStorage.get<number>(STORAGE_KEY_GRID_CARD_TEXT_VERSION) ?? 0) + 1;
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_CARD_TEXT_VERSION, next);
}

/**
 * publishGridCardTextPrefs — 版本号无条件 +1(未发布过按 0 起算, 首次发布即为 1): 冷启动需要
 * 让 @StorageProp 订阅者有初值, 恢复备份后需要让它们知道偏好已换新值并重新渲染, 两种场景都是
 * "通知一次", 与 setGridCardText 的版本号递增同一语义 — 不能只在未设置时才赋初值, 否则恢复
 * 备份时版本号不变, 订阅者收不到通知(见 BackupPage.republishRestoredPrefs)。命名对齐
 * publishPeriodHeaderPrefs/publishScheduleDisplayPrefs, 接入 EntryAbility.onCreate 与
 * BackupPage.republishRestoredPrefs。[context] 本函数不需要读偏好, 仅为与其余 publish*Prefs
 * 签名一致保留。
 */
export function publishGridCardTextPrefs(context: Context): void {
  const next: number = (AppStorage.get<number>(STORAGE_KEY_GRID_CARD_TEXT_VERSION) ?? 0) + 1;
  AppStorage.setOrCreate<number>(STORAGE_KEY_GRID_CARD_TEXT_VERSION, next);
}

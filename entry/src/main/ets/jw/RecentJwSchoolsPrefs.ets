import { preferences } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { KEY_RECENT_JW_SCHOOLS, prefsContextOrNull } from '../utils/AppPrefs';
import { JwSchoolInfo, schoolStableKey } from './JwSchoolInfo';
import { RecentJwSchools } from './RecentJwSchools';
import { PrefsMirror } from '../utils/PrefsMirror';

/**
 * RecentJwSchools 的持久化消费层 — 对应 Android AppPrefs.kt 的
 * getRecentJwSchoolKeys / recordRecentJwSchool / recentJwSchoolKeysFlow 三件套。
 *
 * AppPrefs.ets 一行不改: 通过其已有导出 KEY_RECENT_JW_SCHOOLS 与
 * prefsContextOrNull() 定位同一份 'sleepy_prefs' 偏好文件
 * (AppPrefs.ets 内部 FILE 常量的值, 已逐字核对), 用 @kit.ArkData 的
 * preferences 直读直写, 与 Android 的 SharedPreferences 存取同构。
 *
 * 值格式与 Android 一致: JSON 字符串数组, 例 ["a","b","c"]。
 */
const PREFS_FILE_NAME: string = 'sleepy_prefs';

export function recentJwSchoolKeys(context: Context): string[] {
  try {
    const prefs: preferences.Preferences = preferences.getPreferencesSync(context,
      { name: PREFS_FILE_NAME });
    const raw: preferences.ValueType = prefs.getSync(KEY_RECENT_JW_SCHOOLS, '[]');
    const text: string = PrefsMirror.resolve<string>(PREFS_FILE_NAME, KEY_RECENT_JW_SCHOOLS,
      typeof raw === 'string' ? raw : '[]', '[]');
    return RecentJwSchools.sanitize(decodeRecentJwSchoolKeys(text));
  } catch (e) {
    const mirrored: preferences.ValueType | undefined = PrefsMirror.get(PREFS_FILE_NAME, KEY_RECENT_JW_SCHOOLS);
    return typeof mirrored === 'string'
      ? RecentJwSchools.sanitize(decodeRecentJwSchoolKeys(mirrored)) : [];
  }
}

/** 无 Context 兜底: 与 AppPrefs.prefsContextOrNull() 共用同一应用级上下文。 */
export function recentJwSchoolKeysWithoutContext(): string[] {
  const context: Context | null = prefsContextOrNull();
  return context === null ? [] : recentJwSchoolKeys(context);
}

/** 一次成功导入后调用: 提到最前并落盘, 返回写入后的键列表。 */
export function recordRecentJwSchool(stableKey: string): string[] {
  const context: Context | null = prefsContextOrNull();
  if (context === null) {
    return [];
  }
  const next: string[] = RecentJwSchools.merge(recentJwSchoolKeys(context), stableKey);
  try {
    PrefsMirror.set(PREFS_FILE_NAME, KEY_RECENT_JW_SCHOOLS, encodeRecentJwSchoolKeys(next));
    const prefs: preferences.Preferences = preferences.getPreferencesSync(context,
      { name: PREFS_FILE_NAME });
    prefs.putSync(KEY_RECENT_JW_SCHOOLS, encodeRecentJwSchoolKeys(next));
    prefs.flush();
  } catch (e) {
    // 落盘失败不阻断导入主流程; 内存结果照常返回。
  }
  return next;
}

/** 按记录顺序还原成当前目录里的学校; 已下架的 key 跳过。 */
export function resolveRecentJwSchools(keys: string[],
  schools: JwSchoolInfo[]): JwSchoolInfo[] {
  return RecentJwSchools.resolve(keys, schools);
}

/** Android encodeRecentJwSchoolKeys 同构: org.json.JSONArray 输出形态。 */
function encodeRecentJwSchoolKeys(keys: string[]): string {
  return JSON.stringify(keys);
}

/** Android decodeRecentJwSchoolKeys 同构: 坏 JSON 回空列表, 空白项剔除。 */
function decodeRecentJwSchoolKeys(json: string): string[] {
  try {
    const parsed: Object | null = JSON.parse(json) as Object | null;
    if (!Array.isArray(parsed)) {
      return [];
    }
    const out: string[] = [];
    const arr: Object[] = parsed as Object[];
    for (const item of arr) {
      if (typeof item === 'string' && (item as string).trim().length > 0) {
        out.push(item as string);
      }
    }
    return out;
  } catch (e) {
    return [];
  }
}

/** 导入成功后的一站式入口: 用 stableKey 记录最近学校并返回最新列表。 */
export function touchRecentJwSchool(school: JwSchoolInfo): string[] {
  return recordRecentJwSchool(schoolStableKey(school));
}

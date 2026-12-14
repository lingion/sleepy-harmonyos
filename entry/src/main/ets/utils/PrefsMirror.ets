/**
 * PrefsMirror — 进程内偏好镜像 (Previewer/mock 环境兜底)。
 *
 * Previewer 的 Preferences 原生实现可能不可用 (日志特征:
 * "NativePreferences GetRealPath: The path can not be relative path")。
 * getPreferencesSync 返回实例但 putSync/getSync 失败, 表现为"设置写了读不回"。
 *
 * 语义: 写入先落镜像再尝试原生; 读取在原生缺键 (返回值 === fallback) 时回落镜像。
 * 真机原生持久化成功时原生值优先, 行为不变; 仅 mock 环境受益。
 * 按 preferences 文件名分桶, 与 AppPrefs/CustomTheme/ReminderPrefs 等各自独立文件一致。
 */

import { preferences } from '@kit.ArkData';

const buckets = new Map<string, Map<string, preferences.ValueType>>();

function bucket(file: string): Map<string, preferences.ValueType> {
  let b: Map<string, preferences.ValueType> | undefined = buckets.get(file);
  if (!b) {
    b = new Map<string, preferences.ValueType>();
    buckets.set(file, b);
  }
  return b;
}

export class PrefsMirror {
  static set(file: string, key: string, value: preferences.ValueType): void {
    bucket(file).set(key, value);
  }

  static has(file: string, key: string): boolean {
    return bucket(file).has(key);
  }

  static get(file: string, key: string): preferences.ValueType | undefined {
    return bucket(file).get(key);
  }

  static delete(file: string, key: string): void {
    bucket(file).delete(key);
  }

  /** 整文件清空 — clearSync 的镜像同步 */
  static clear(file: string): void {
    buckets.delete(file);
  }

  /** 全量快照 — getAllSync 的镜像合并用 (原生缺键时补镜像) */
  static entries(file: string): Map<string, preferences.ValueType> {
    const b: Map<string, preferences.ValueType> | undefined = buckets.get(file);
    return b ? new Map<string, preferences.ValueType>(b) : new Map<string, preferences.ValueType>();
  }

  /**
   * 原生读取结果回落: 原生值 === fallback 且镜像有键 → 用镜像值。
   * 原生值与 fallback 不同 (真实持久化值) → 原样返回。
   */
  static resolve<T>(file: string, key: string, nativeValue: T, fallback: T): T {
    if (nativeValue !== fallback) {
      return nativeValue;
    }
    const b: Map<string, preferences.ValueType> | undefined = buckets.get(file);
    if (b && b.has(key)) {
      return b.get(key) as T;
    }
    return nativeValue;
  }
}

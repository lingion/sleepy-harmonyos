/**
 * VersionUtils — 应用版本信息读取
 * 鸿蒙版: 用 bundleManager 读取真实 bundle 版本, 替代 Android BuildConfig.VERSION_NAME/VERSION_CODE
 * 对齐 Android VersionUtils.kt 的语义比较能力。
 */
import { bundleManager } from '@kit.AbilityKit';

/** 当前应用版本名 (如 "1.0.68", 编码规则与 Android 一致: major*10000 + minor*100 + patch) */
export function getVersionName(): string {
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    return info.versionName;
  } catch (e) {
    console.error(`[VersionUtils] getVersionName failed: ${e instanceof Error ? e.message : String(e)}`);
    return '1.0.0';
  }
}

/** 当前应用版本号 (整数 versionCode) */
export function getVersionCode(): number {
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    return info.versionCode;
  } catch (e) {
    console.error(`[VersionUtils] getVersionCode failed: ${e instanceof Error ? e.message : String(e)}`);
    return 1;
  }
}

/**
 * 语义版本比较 — 对齐 Android VersionUtils.compare()
 * 解析版本串中的数字段逐段比较, 返回 -1/0/1。
 * 支持 "v1.2.3"、"1.2.3-debug" 等。
 */
export function compareVersion(left: string, right: string): number {
  const toParts = (v: string): number[] => {
    const stripped = v.replace(/^v/i, '');
    const matches = stripped.match(/\d+/g);
    if (!matches || matches.length === 0) return [0];
    return matches.map(s => parseInt(s));
  };
  const a = toParts(left);
  const b = toParts(right);
  const len = Math.max(a.length, b.length);
  for (let i = 0; i < len; i++) {
    const av = a[i] ?? 0;
    const bv = b[i] ?? 0;
    if (av !== bv) return av < bv ? -1 : 1;
  }
  return 0;
}

/**
 * VersionUtils — 应用版本信息读取
 * 鸿蒙版: 用 bundleManager 读取真实 bundle 版本, 替代 Android BuildConfig.VERSION_NAME/VERSION_CODE
 * 对齐 Android VersionUtils.kt 的语义比较能力。
 */
import { bundleManager } from '@kit.AbilityKit';

/**
 * 当前应用版本名 (如 "1.1.3")。
 * versionCode 不是由版本名按公式算出的: 1.1.0 首次提交对应 10100, 复审重提后顺延到
 * 10101; 之后 1.1.0.1/.2/.3 每次提交各顺延一位, 到 10104。应用市场要求 versionCode
 * 严格递增, 若 1.1.3 套用 major*10000+minor*100+patch 会得到 10103, 低于已用过的
 * 10104, 无法提交; 因此 versionCode 只按提交顺序继续往后顺延一位, 为 10105, 不再与
 * 版本名数字对应。
 */
export function getVersionName(): string {
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    // Previewer/无 bundleInfo 场景 versionName 可能是空串, 空串会让版本行只剩一个字符宽度
    if (info.versionName !== undefined && info.versionName !== null && info.versionName.length > 0) {
      return info.versionName;
    }
    return '1.1.3';
  } catch (e) {
    console.error(`[VersionUtils] getVersionName failed: ${e instanceof Error ? e.message : String(e)}`);
    // 回落值必须与 AppScope/app.json5 的 versionName 同值, 否则关于页会显示不存在的版本
    return '1.1.3';
  }
}

/** 当前应用版本号 (整数 versionCode) */
export function getVersionCode(): number {
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    // Previewer 里 versionCode 会返回 0, 关于页会显示「构建 0」; 0 视为无效值回落 app.json5 真值
    if (info.versionCode > 0) {
      return info.versionCode;
    }
    return 10105;
  } catch (e) {
    console.error(`[VersionUtils] getVersionCode failed: ${e instanceof Error ? e.message : String(e)}`);
    // 回落值与 AppScope/app.json5 的 versionCode 同值 (1.1.3 对应 10105, 按提交顺序顺延, 不是公式算出的)
    return 10105;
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

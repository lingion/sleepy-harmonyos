import { JwSchoolInfo, schoolStableKey } from './JwSchoolInfo';

/**
 * 对应 Android data/jw/RecentJwSchools.kt (object)。
 * 教务直连「最近导入的学校」纯逻辑 — 只存 [schoolStableKey]，不存名称/URL。
 *
 * 目录条目会被重排或改名，stableKey 是唯一稳定的身份；显示时再回目录解析，
 * 因此目录删掉的学校会自动从卡片消失，不会留下一个点不动的死条目。
 */
export class RecentJwSchools {
  static readonly MAX_ENTRIES: number = 3;

  private constructor() {
  }

  /** 一次成功导入后把 key 提到最前，去重并截断；空 key 不写入也不打乱既有顺序。 */
  static merge(existing: string[], importedKey: string, limit: number = RecentJwSchools.MAX_ENTRIES): string[] {
    if (limit <= 0) {
      throw new Error('recent school limit must be positive');
    }
    if (importedKey.trim().length === 0) {
      return RecentJwSchools.sanitize(existing, limit);
    }
    const next: string[] = [];
    next.push(importedKey);
    for (const key of existing) {
      if (key.trim().length === 0 || key === importedKey || next.includes(key)) {
        continue;
      }
      next.push(key);
      if (next.length === limit) {
        break;
      }
    }
    return next.slice(0, limit);
  }

  /** 读盘兜底：坏数据、重复项、超长列表都在这里收敛。 */
  static sanitize(keys: string[], limit: number = RecentJwSchools.MAX_ENTRIES): string[] {
    if (limit <= 0) {
      throw new Error('recent school limit must be positive');
    }
    const out: string[] = [];
    for (const key of keys) {
      if (key.trim().length === 0 || out.includes(key)) {
        continue;
      }
      out.push(key);
      if (out.length === limit) {
        break;
      }
    }
    return out;
  }

  /** 按记录顺序还原成当前目录里的学校；已下架的 key 直接跳过。 */
  static resolve(keys: string[], schools: JwSchoolInfo[],
    limit: number = RecentJwSchools.MAX_ENTRIES): JwSchoolInfo[] {
    const byKey: Map<string, JwSchoolInfo> = new Map<string, JwSchoolInfo>();
    for (const school of schools) {
      byKey.set(schoolStableKey(school), school);
    }
    const out: JwSchoolInfo[] = [];
    for (const key of RecentJwSchools.sanitize(keys, limit)) {
      const hit: JwSchoolInfo | undefined = byKey.get(key);
      if (hit !== undefined) {
        out.push(hit);
      }
    }
    return out;
  }
}

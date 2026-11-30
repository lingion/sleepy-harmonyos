/**
 * 对应 Android data/jw/Eams5PathPrefix.kt。
 * 2026-09 211 批量收录: EAMS5 (supwisdom 新版) 课表 API 路径前缀推断。
 *
 * 同一 supwisdom 平台存在两种部署前缀:
 *   - 合肥工业大学: /eams5-student/for-std/... (jxglstu.hfut.edu.cn)
 *   - 安徽大学 / 矿大北京: /student/for-std/... (jw.ahu.edu.cn / jwxt.cumtb.edu.cn)
 *
 * 纯函数 (无平台依赖), WebView fetch JS 注入前调用; 推断失败
 * 默认合工大形态保证向后兼容。
 */
export class Eams5PathPrefix {
  /** 合工大形态默认前缀 */
  static readonly DEFAULT: string = '/eams5-student';

  /** supwisdom 新版短前缀 (安大/矿大北京) */
  static readonly STUDENT: string = '/student';

  private constructor() {
  }

  /** 由学校条目 URL 推断该校的 API 前缀 */
  static fromSchoolUrl(url: string): string {
    const u: string = url.toLowerCase();
    // 显式 /eams5-student/ 路径 → 合工大形态
    if (u.includes('/eams5-student')) {
      return Eams5PathPrefix.DEFAULT;
    }
    // for-std/student 路径且无 eams5 段 → supwisdom 新版短前缀
    if (u.includes('/for-std/') || u.includes('/student/')) {
      return Eams5PathPrefix.STUDENT;
    }
    return Eams5PathPrefix.DEFAULT;
  }
}

/** fetch JS 占位符 (UI 层 EAMS5_FETCH_JS 模板 + 测试共用同一符号) */
export const EAMS5_PREFIX_PLACEHOLDER: string = '__EAMS5_PREFIX__';

/** 测试与生产共用的顶层便捷函数 */
export function eams5PathPrefixFor(url: string): string {
  return Eams5PathPrefix.fromSchoolUrl(url);
}

/**
 * EAMS5 course-table HTML 解析出的 studentId 正则模式 (兼容多形态)。
 * 上游 supwisdom 平台 studentId 写法不统一, 实测 6 种形态都能出现:
 *   A. var studentId = '2024210001';   B. var studentId="2024210001";
 *   C. studentId:'2024210001',        D. studentId: "2024210001",
 *   E. studentId=2024210001;          F. studentId=2024210001&...
 * 当前 regex: 键名 studentId + 分隔符 [=:] + 可选引号 + 值 + 可选引号,
 * 返回值允许 A-Za-z0-9, 第一个匹配即返回。
 */
export const EAMS5_STUDENT_ID_REGEX_SRC: string =
  'studentId\\s*[=:]\\s*[\'"]?([A-Za-z0-9]+)[\'"]?';
export const EAMS5_STUDENT_ID_REGEX: RegExp = new RegExp(EAMS5_STUDENT_ID_REGEX_SRC);

/** 从 EAMS5 /for-std/course-table/info HTML 中提取 studentId, 失败返回 null */
export function extractEams5StudentId(html: string): string | null {
  const m: RegExpExecArray | null = EAMS5_STUDENT_ID_REGEX.exec(html);
  if (m === null) {
    return null;
  }
  const value: string = m.length > 1 ? m[1] : '';
  return value.trim().length > 0 ? value : null;
}

/**
 * 检测 fetch 最终 URL 是否被重定向到登录页 (会话失效标志)。
 * upstream 302 重定向到 /eams5-student/login 或 /student/login。
 */
export function isEams5LoginRedirect(finalUrl: string): boolean {
  if (finalUrl.trim().length === 0) {
    return false;
  }
  return finalUrl.includes('/login') || finalUrl.includes('login?');
}

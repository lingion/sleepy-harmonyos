import { JwSchoolInfo } from './JwSchoolInfo';
import { JwProtocol } from './JwProtocol';

/**
 * 对应 Android data/jw/JwImportReport.kt (object)。
 * 未验证学校导入成功后的可粘贴报告文本（离线回路）。
 *
 * 隐私边界（结构性保证）：输入只有学校侧公开信息 + 计数 + 版本号 + 日期，
 * 函数签名不接触账号、口令、session — 报告文本里不可能出现凭据。
 */
export class JwImportReport {
  private constructor() {
  }

  /** QQ 群粘贴行的头部标记 — 维护者抓报告的第一道过滤。 */
  static readonly PASTE_MARKER: string = '[Sleepy导入成功]';

  /** type 缺失时的占位（不写 null, 避免被当成数据损坏）。 */
  static readonly UNKNOWN: string = 'unknown';

  /**
   * Android 版本以 LocalDate.now(AppClock) 取日期; ArkTS 侧由调用方传
   * "YYYY-MM-DD" 文本（与 Android LocalDate.toString() 同形）。
   */
  static build(school: JwSchoolInfo, courseCount: number, versionName: string,
    versionCode: number, date: string): string {
    const lines: string[] = [];
    lines.push(JwImportReport.PASTE_MARKER);
    lines.push('app=' + versionName + ' (' + String(versionCode) + ')');
    lines.push('date=' + date);
    lines.push('school=' + school.name);
    const catalogId: string = school.catalogId === undefined ? '' : school.catalogId;
    lines.push('catalogId=' + (catalogId.trim().length > 0 ? catalogId : JwImportReport.UNKNOWN));
    lines.push('status=' + school.status);
    const type: string | null = school.type;
    lines.push('protocol=' + (type !== null && type !== undefined
      ? JwProtocol.displayName(type) : JwImportReport.UNKNOWN)
      + ' (' + (type !== null && type !== undefined ? type : JwImportReport.UNKNOWN) + ')');
    const url: string = school.url === undefined ? '' : school.url;
    lines.push('url=' + (url.trim().length > 0 ? url : JwImportReport.UNKNOWN));
    lines.push('courses=' + String(courseCount));
    return lines.join('\n');
  }
}

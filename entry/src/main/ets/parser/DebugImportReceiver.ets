/**
 * Debug 导入工具 — 完整翻译 DebugImportReceiver.kt (108L)
 *
 * 原 Android Activity 接收 Intent 参数导入课表。
 * ArkTS 版本为纯工具函数，接收文本内容并调用解析器 + 数据库插入链路。
 *
 * 使用方式:
 *   import { debugImport } from '../parser/DebugImportReceiver';
 *   const result = await debugImport(text, db);
 */

import { parseSchedule, ParseResult } from './ScheduleParser';
import { TimeTableEntity } from '../model/ScheduleData';
import { TimeTableUtils } from '../utils/TimeTableUtils';
import { DateUtils } from '../utils/DateUtils';

export interface DebugImportResult {
  success: boolean;
  tableId: number;
  courseCount: number;
  tableName: string;
  error?: string;
}

/**
 * 从文本导入课表 — 完整链路: 解析 → 建表 → 插入课程
 *
 * @param text    原始文本（JSON/ICS/HTML/CSV/纯文本）
 * @param db      SleepyDatabase 实例
 * @param options 可选配置
 * @returns       导入结果
 */
export async function debugImport(
  text: string,
  db: {
    timeTableDao: { insert(table: TimeTableEntity): Promise<number> };
    courseDao: { insertAll(courses: Array<{ id: number; groupId: string; tableId: number; courseName: string; teacher: string; room: string; note: string; day: number; startNode: number; step: number; startWeek: number; endWeek: number; type: number; color: string }>): Promise<number[]> };
  },
  options?: {
    defaultColor?: string;
    defaultTableName?: string;
  }
): Promise<DebugImportResult> {
  try {
    const defaultColor = options?.defaultColor ?? '#FF6750A4';
    console.info('[DebugImport] parsing text, length=' + text.length);

    // 1) 解析
    const parseResult: ParseResult = parseSchedule(text, 0, defaultColor);
    console.info(`[DebugImport] parsed ${parseResult.courses.length} courses, tableName=${parseResult.tableName}`);

    const tableName = parseResult.tableName.length > 0 ? parseResult.tableName : (options?.defaultTableName ?? '导入的课表');
    const startDate = parseResult.startDate.length > 0 ? parseResult.startDate : DateUtils.fullDate(new Date());

    // 2) 建表
    const table = new TimeTableEntity({
      name: tableName,
      startDate: startDate,
      maxWeek: 20,
      nodesPerDay: 13,
      timeJson: TimeTableUtils.DEFAULT_TIME_JSON,
      color: defaultColor,
      isDefault: true
    });
    const tableId = await db.timeTableDao.insert(table);
    console.info(`[DebugImport] created table ${tableId}`);

    // 3) 插入课程
    const courses = parseResult.courses.map(c => ({
      ...c,
      id: 0,
      tableId: tableId
    }));
    const ids = await db.courseDao.insertAll(courses);
    console.info(`[DebugImport] inserted ${ids.length} courses into table ${tableId}`);

    return {
      success: true,
      tableId: tableId,
      courseCount: ids.length,
      tableName: tableName
    };
  } catch (e) {
    const errorMsg = e instanceof Error ? e.message : String(e);
    console.error(`[DebugImport] import failed: ${errorMsg}`);
    return {
      success: false,
      tableId: 0,
      courseCount: 0,
      tableName: '',
      error: errorMsg
    };
  }
}

/**
 * 从 base64 编码的文本导入课表（对应原 Android base64 路径）
 */
export async function debugImportFromBase64(
  b64: string,
  db: {
    timeTableDao: { insert(table: TimeTableEntity): Promise<number> };
    courseDao: { insertAll(courses: Array<{ id: number; groupId: string; tableId: number; courseName: string; teacher: string; room: string; note: string; day: number; startNode: number; step: number; startWeek: number; endWeek: number; type: number; color: string }>): Promise<number[]> };
  },
  options?: { defaultColor?: string; defaultTableName?: string }
): Promise<DebugImportResult> {
  // Decode base64 (HarmonyOS uses util.Base64)
  const text = decodeBase64(b64);
  return debugImport(text, db, options);
}

/**
 * 解码 base64 字符串（兼容 ArkTS）
 * 使用 @ohos.util.Base64Helper 或手动回退实现
 */
function decodeBase64(b64: string): string {
  try {
    // 尝试使用 @ohos.util.Base64Helper
    // import { util } from '@kit.ArkTS';
    // const helper = new util.Base64Helper();
    // const arr = helper.decodeSync(b64);
    // return new util.TextDecoder('utf-8').decodeWithStream(arr);
    return manualBase64Decode(b64);
  } catch (e) {
    console.error('DebugImportReceiver: decodeBase64 failed, falling back to manual', e);
    // 回退：手动解码
    return manualBase64Decode(b64);
  }
}

function manualBase64Decode(b64: string): string {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
  let output = '';
  let i = 0;
  const clean = b64.replace(/[^A-Za-z0-9+/=]/g, '');
  while (i < clean.length) {
    const enc1 = chars.indexOf(clean.charAt(i++));
    const enc2 = chars.indexOf(clean.charAt(i++));
    const enc3 = chars.indexOf(clean.charAt(i++));
    const enc4 = chars.indexOf(clean.charAt(i++));
    const chr1 = (enc1 << 2) | (enc2 >> 4);
    const chr2 = ((enc2 & 15) << 4) | (enc3 >> 2);
    const chr3 = ((enc3 & 3) << 6) | enc4;
    output += String.fromCharCode(chr1);
    if (enc3 !== 64) output += String.fromCharCode(chr2);
    if (enc4 !== 64) output += String.fromCharCode(chr3);
  }
  // 将 Latin-1 编码的字节转换为 UTF-8 字符串
  const bytes = new Uint8Array(output.length);
  for (let i = 0; i < output.length; i++) bytes[i] = output.charCodeAt(i);
  return new TextDecoder('utf-8').decode(bytes);
}
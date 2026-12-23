/**
 * ParserText — 解析过程中给用户看的说明文字, 按当前语言取资源。
 *
 * 解析器是纯函数, 拿不到页面的 context, 统一走 LocalizedText。
 * 取不到(单元测试或初始化之前)时给一句通用说明加上参数, 不露出键名。
 */

import { localizedText } from '../utils/LocalizedText';

/** 会直接当名称写进课表的键, 通用说明不适用 */
function fallbackFor(key: string, args: (string | number)[]): string {
  if (key === 'parse_unnamed_course') return '未命名';
  if (key === 'pg_imported_table') return '导入的课表';
  if (key === 'parse_imported_format_table') return `导入的课表 ${args.join(' ')}`.trim();
  if (key === 'edit_table_max_week') return '总周数';
  if (key === 'parse_label_nodes_per_day') return '每天节数';
  const hint: string = key.startsWith('parse_warn_') ? '部分内容已自动调整' : '无法识别这份课表内容';
  return args.length > 0 ? `${hint}: ${args.join(' ')}` : hint;
}

export function parserText(key: string, ...args: (string | number)[]): string {
  return localizedText(key, fallbackFor(key, args), ...args);
}

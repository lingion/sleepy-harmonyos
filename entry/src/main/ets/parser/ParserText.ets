/**
 * ParserText — 解析过程中给用户看的说明文字, 按当前语言取资源。
 *
 * 解析器是纯函数, 拿不到页面的 context, 统一从 AppPrefs 取。
 * 取不到(单元测试或初始化之前)时返回键名与参数, 不写死某一种语言。
 */

import { Context } from '@kit.AbilityKit';
import { prefsContextOrNull } from '../utils/AppPrefs';

export function parserText(key: string, ...args: (string | number)[]): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx !== null) {
    try {
      return ctx.resourceManager.getStringByNameSync(key, ...args);
    } catch (e) {
      console.error(`ParserText: missing ${key}`, e);
    }
  }
  return args.length > 0 ? `${key} ${args.join(' ')}` : key;
}

/**
 * ImportTextDecoder — 用户挑来的课表文件按实际编码解码。
 *
 * 依次认: 带 BOM 或按零字节分布认出的 UTF-16, 严格 UTF-8, GBK (中文版 Excel 另存的 CSV)。
 * 都不成立时抛 FILE_ENCODING_MESSAGE, 不把乱码交给解析器。
 */
import { util } from '@kit.ArkTS';
import { utf8Decode, utf8Encode } from './MigrationZip';

export const FILE_ENCODING_MESSAGE: string = 'file_encoding_unsupported';

/** 返回解码后的文本, 不含 BOM */
export function decodeImportText(bytes: Uint8Array): string {
  if (bytes.length >= 2 && bytes[0] === 0xFF && bytes[1] === 0xFE) {
    return decodeUtf16(bytes, 2, true);
  }
  if (bytes.length >= 2 && bytes[0] === 0xFE && bytes[1] === 0xFF) {
    return decodeUtf16(bytes, 2, false);
  }
  // 课表文本里不会有零字节, 出现就只可能是不带 BOM 的 UTF-16
  const zero: number = bytes.indexOf(0);
  if (zero >= 0) {
    return decodeUtf16(bytes, 0, zero % 2 === 1);
  }
  if (isUtf8(bytes)) {
    const text: string = utf8Decode(bytes);
    return text.charCodeAt(0) === 0xFEFF ? text.substring(1) : text;
  }
  try {
    const decoder: util.TextDecoder = util.TextDecoder.create('gbk', { fatal: true });
    return decoder.decodeToString(bytes);
  } catch (e) {
    console.warn(`[ImportTextDecoder] gbk decode failed: ${String(e)}`);
    throw new Error(FILE_ENCODING_MESSAGE);
  }
}

/** 解码再编码能原样还原, 才算合法 UTF-8 */
function isUtf8(bytes: Uint8Array): boolean {
  const again: Uint8Array = utf8Encode(utf8Decode(bytes));
  if (again.length !== bytes.length) return false;
  for (let i: number = 0; i < bytes.length; i++) {
    if (again[i] !== bytes[i]) return false;
  }
  return true;
}

function decodeUtf16(bytes: Uint8Array, from: number, littleEndian: boolean): string {
  if ((bytes.length - from) % 2 !== 0) {
    throw new Error(FILE_ENCODING_MESSAGE);
  }
  let out: string = '';
  for (let i: number = from; i < bytes.length; i += 2) {
    const low: number = littleEndian ? bytes[i] : bytes[i + 1];
    const high: number = littleEndian ? bytes[i + 1] : bytes[i];
    out += String.fromCharCode((high << 8) | low);
  }
  return out;
}

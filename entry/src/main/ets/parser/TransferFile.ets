/**
 * 导入导出共用的文件读写与文件名处理。
 *
 * writeSync 与 readSync 都只保证处理「至多」请求的字节数, 真机上写往外部存储或云盘时
 * 会返回比请求更小的值, 所以这里循环到全部写完或读到末尾, 并且无论成败都关闭句柄。
 */
import { fileIo } from '@kit.CoreFileKit';
import { utf8Encode } from '../utils/MigrationZip';

/** readBytesFromUri 超过上限时的错误文本, 调用方据此给出过大提示 */
export const FILE_TOO_LARGE_MESSAGE: string = 'File exceeds the supported size.';

const READ_CHUNK_BYTES: number = 64 * 1024;

/** 文件名安全化: 去掉路径分隔符、系统保留字符与控制字符; 结果为空时用 sleepy */
export function safeExportFileName(raw: string): string {
  let out: string = '';
  for (let i: number = 0; i < raw.length; i++) {
    const code: number = raw.charCodeAt(i);
    if (code < 0x20 || code === 0x7F || '/\\:*?"<>|'.indexOf(raw.charAt(i)) >= 0) {
      continue;
    }
    out += raw.charAt(i);
  }
  const trimmed: string = out.trim();
  return trimmed.length === 0 ? 'sleepy' : trimmed;
}

/** 覆盖写入字节, 直到全部写完 */
export function writeBytesToUri(uri: string, bytes: Uint8Array): void {
  const file: fileIo.File = fileIo.openSync(uri,
    fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
  try {
    let offset: number = 0;
    while (offset < bytes.length) {
      const chunk: ArrayBuffer = bytes.slice(offset).buffer as ArrayBuffer;
      const written: number = fileIo.writeSync(file.fd, chunk);
      if (written <= 0) {
        throw new Error('Unable to write the complete file.');
      }
      offset += written;
    }
    fileIo.fsyncSync(file.fd);
  } finally {
    fileIo.closeSync(file);
  }
}

export function writeTextToUri(uri: string, text: string): void {
  writeBytesToUri(uri, utf8Encode(text));
}

/** 读到文件末尾; 超过 maxBytes 时抛错, 避免把超大文件整个读进内存 */
export function readBytesFromUri(uri: string, maxBytes: number): Uint8Array {
  const file: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
  try {
    const chunks: Uint8Array[] = [];
    let total: number = 0;
    while (true) {
      const buffer: ArrayBuffer = new ArrayBuffer(READ_CHUNK_BYTES);
      const count: number = fileIo.readSync(file.fd, buffer);
      if (count <= 0) {
        break;
      }
      total += count;
      if (total > maxBytes) {
        throw new Error(FILE_TOO_LARGE_MESSAGE);
      }
      chunks.push(new Uint8Array(buffer, 0, count));
    }
    const out: Uint8Array = new Uint8Array(total);
    let offset: number = 0;
    for (const chunk of chunks) {
      out.set(chunk, offset);
      offset += chunk.length;
    }
    return out;
  } finally {
    fileIo.closeSync(file);
  }
}

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

/**
 * 对应 Android data/jw/WakeUpV6170Crypto.kt。
 * WakeUp 分享口令协议的底层字节原语 — 拾光 GLOBAL_TOOLS/wake_up.js v6.1.70 的移植实现。
 *
 * 出处: shiguang_warehouse `schools/resources/GLOBAL_TOOLS/wake_up.js`（致谢见许可页）。
 * 每个函数的输出与 vendor JS 逐字节相等，由 vendor JS 金标向量锁定 —
 * 教务跨仓验证 SOP 跨语言 invariant 铁律。
 *
 * 私有 DES 并非标准 DES（IP/FP/E/P/PC1/PC2 表与位序来自 WakeUP v6.1.70 官方协议，
 * PC2 含重复索引，位序 LSB-first），禁止替换为标准 cryptoFramework 对称加密实现。
 */
export class WakeUpV6170Crypto {
  private constructor() {
  }

  static md5Bytes(text: string): Uint8Array {
    const bytes: Uint8Array = new util.TextEncoder().encodeInto(text);
    const md: cryptoFramework.Md = cryptoFramework.createMd('MD5');
    md.updateSync({ data: bytes });
    const digest: cryptoFramework.DataBlob = md.digestSync();
    return digest.data;
  }

  static md5Hex(text: string): string {
    return WakeUpV6170Crypto.toHexLower(WakeUpV6170Crypto.md5Bytes(text));
  }

  static md5Upper(text: string): string {
    return WakeUpV6170Crypto.md5Hex(text).toUpperCase();
  }

  static bytesToBase64(bytes: Uint8Array): string {
    const helper: util.Base64Helper = new util.Base64Helper();
    return helper.encodeToStringSync(bytes);
  }

  static base64ToBytes(text: string): Uint8Array {
    const helper: util.Base64Helper = new util.Base64Helper();
    return helper.decodeSync(text);
  }

  /** ISO-8859-1: 每个字节直接映射到同码位字符。 */
  static bytesToLatin1(bytes: Uint8Array): string {
    let out: string = '';
    for (let i = 0; i < bytes.length; i++) {
      out += String.fromCharCode(bytes[i] & 0xFF);
    }
    return out;
  }

  static bytesToUtf8(bytes: Uint8Array): string {
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }

  /** JS encodeURIComponent 后按 Android URLEncoder 语义改写: !'()* 转 %XX, 空格转 +。 */
  static androidQuote(value: string): string {
    let out: string = '';
    for (let i = 0; i < value.length; i++) {
      const code: number = value.charCodeAt(i);
      const ch: string = value.charAt(i);
      if ((code >= 97 && code <= 122) || (code >= 65 && code <= 90)
        || (code >= 48 && code <= 57) || code === 45 || code === 95
        || code === 46 || code === 126) {
        out += ch;
      } else if (code === 32) {
        out += '+';
      } else {
        // Java 对不成对代理单元按 '?' 编码; BMP 单元走 UTF-8。
        const unitBytes: Uint8Array = (code >= 0xD800 && code <= 0xDFFF)
          ? WakeUpV6170Crypto.singleByte(0x3F)
          : new util.TextEncoder().encodeInto(ch);
        for (let b = 0; b < unitBytes.length; b++) {
          const v: number = unitBytes[b] & 0xFF;
          out += '%' + WakeUpV6170Crypto.HEX_UPPER.charAt(v >> 4)
            + WakeUpV6170Crypto.HEX_UPPER.charAt(v & 0xF);
        }
      }
    }
    return out;
  }

  /** vendor 逐字面对应 wakeupFormEncode: 键不编码, 值走 androidQuote, & 连接。 */
  static formEncode(items: WakeUpKvPair[]): string {
    const parts: string[] = [];
    for (const item of items) {
      parts.push(item.key + '=' + WakeUpV6170Crypto.androidQuote(item.value));
    }
    return parts.join('&');
  }

  /** 每字节两个 nibble 各自反序后各写 2 位小写十六进制: 4 字符/字节。 */
  static nativeHexEncode(bytes: Uint8Array): string {
    let out: string = '';
    for (let i = 0; i < bytes.length; i++) {
      const b: number = bytes[i] & 0xFF;
      out += WakeUpV6170Crypto.toHexByte(WakeUpV6170Crypto.reverseNibble(b & 0x0F));
      out += WakeUpV6170Crypto.toHexByte(WakeUpV6170Crypto.reverseNibble((b >> 4) & 0x0F));
    }
    return out;
  }

  /** 只读每组第 2/4 字符; 尾部不足 4 字符的残组丢弃(与 vendor slice 语义一致)。 */
  static nativeHexDecode(text: string): Uint8Array {
    const usable: number = Math.floor(text.length / 4) * 4;
    const out: Uint8Array = new Uint8Array(Math.floor(usable / 4));
    for (let i = 0; i < out.length; i++) {
      const low: number = WakeUpV6170Crypto.reverseNibble(WakeUpV6170Crypto.hexDigit(text.charAt(i * 4 + 1)));
      const high: number = WakeUpV6170Crypto.reverseNibble(WakeUpV6170Crypto.hexDigit(text.charAt(i * 4 + 3)));
      out[i] = (low | (high << 4)) & 0xFF;
    }
    return out;
  }

  /** 标准 RC4, KSA 密钥走 UTF-8 字节(vendor wakeupToBytes 对字符串即 TextEncoder)。 */
  static rc4(data: string, key: string): Uint8Array {
    return WakeUpV6170Crypto.rc4Raw(new util.TextEncoder().encodeInto(data), key);
  }

  /** RC4 字节输入版(解密响应 data 段用; KSA/PRGA 与字符串版共享)。 */
  static rc4Raw(data: Uint8Array, key: string): Uint8Array {
    const keyBytes: Uint8Array = new util.TextEncoder().encodeInto(key);
    const state: Uint8Array = new Uint8Array(256);
    for (let i = 0; i < 256; i++) {
      state[i] = i & 0xFF;
    }
    let j: number = 0;
    for (let i = 0; i < 256; i++) {
      j = (j + state[i] + keyBytes[i % keyBytes.length]) & 0xFF;
      const tmp: number = state[i];
      state[i] = state[j];
      state[j] = tmp & 0xFF;
    }
    const output: Uint8Array = new Uint8Array(data.length);
    let x: number = 0;
    let y: number = 0;
    for (let k = 0; k < data.length; k++) {
      x = (x + 1) & 0xFF;
      y = (y + state[x]) & 0xFF;
      const tmp: number = state[x];
      state[x] = state[y];
      state[y] = tmp & 0xFF;
      output[k] = (data[k] ^ state[(state[x] + state[y]) & 0xFF]) & 0xFF;
    }
    return output;
  }

  private static readonly HEX_LOWER: string = '0123456789abcdef';
  private static readonly HEX_UPPER: string = '0123456789ABCDEF';

  private static singleByte(value: number): Uint8Array {
    const out: Uint8Array = new Uint8Array(1);
    out[0] = value & 0xFF;
    return out;
  }

  private static toHexLower(bytes: Uint8Array): string {
    let out: string = '';
    for (let i = 0; i < bytes.length; i++) {
      out += WakeUpV6170Crypto.toHexByte(bytes[i] & 0xFF);
    }
    return out;
  }

  private static toHexByte(value: number): string {
    const v: number = value & 0xFF;
    return WakeUpV6170Crypto.HEX_LOWER.charAt(v >> 4) + WakeUpV6170Crypto.HEX_LOWER.charAt(v & 0xF);
  }

  private static reverseNibble(value: number): number {
    return ((value & 1) << 3) | ((value & 2) << 1) | ((value & 4) >> 1) | ((value & 8) >> 3);
  }

  private static hexDigit(ch: string): number {
    const parsed: number = parseInt(ch, 16);
    return isNaN(parsed) ? 0 : parsed;
  }

  // ---- 私有 DES (非标准! 表值与 vendor wake_up.js 逐字相等) ----

  private static readonly DES_IP: number[] = [57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3, 61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7, 56, 48, 40, 32, 24, 16, 8, 0, 58, 50, 42, 34, 26, 18, 10, 2, 60, 52, 44, 36, 28, 20, 12, 4, 62, 54, 46, 38, 30, 22, 14, 6];
  private static readonly DES_FP: number[] = [39, 7, 47, 15, 55, 23, 63, 31, 38, 6, 46, 14, 54, 22, 62, 30, 37, 5, 45, 13, 53, 21, 61, 29, 36, 4, 44, 12, 52, 20, 60, 28, 35, 3, 43, 11, 51, 19, 59, 27, 34, 2, 42, 10, 50, 18, 58, 26, 33, 1, 41, 9, 49, 17, 57, 25, 32, 0, 40, 8, 48, 16, 56, 24];
  private static readonly DES_E: number[] = [31, 0, 1, 2, 3, 4, 3, 4, 5, 6, 7, 8, 7, 8, 9, 10, 11, 12, 11, 12, 13, 14, 15, 16, 15, 16, 17, 18, 19, 20, 19, 20, 21, 22, 23, 24, 23, 24, 25, 26, 27, 28, 27, 28, 29, 30, 31, 0];
  private static readonly DES_P: number[] = [15, 6, 19, 20, 28, 11, 27, 16, 0, 14, 22, 25, 4, 17, 30, 9, 1, 7, 23, 13, 31, 26, 2, 8, 18, 12, 29, 5, 21, 10, 3, 24];
  private static readonly DES_PC1: number[] = [56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35, 62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3];
  private static readonly DES_PC2: number[] = [13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9, 22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1, 40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 46, 43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31];
  private static readonly DES_SHIFTS: number[] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1];
  private static readonly DES_SBOX: number[][][] = [
    [
      [14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7],
      [0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8],
      [4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0],
      [15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13]
    ],
    [
      [15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10],
      [3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1, 10, 6, 9, 11, 5],
      [0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15],
      [13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9]
    ],
    [
      [10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8],
      [13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1],
      [13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7],
      [1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12]
    ],
    [
      [7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15],
      [13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9],
      [10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4],
      [3, 15, 0, 6, 10, 1, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14]
    ],
    [
      [2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9],
      [14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6],
      [4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14],
      [11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3]
    ],
    [
      [12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11],
      [10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8],
      [9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6],
      [4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13]
    ],
    [
      [4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1],
      [13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6],
      [1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2],
      [6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12]
    ],
    [
      [13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7],
      [1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2],
      [7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8],
      [2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11]
    ]
  ];

  private static bitsFromBytes(bytes: Uint8Array): number[] {
    const bits: number[] = new Array<number>(bytes.length * 8);
    for (let i = 0; i < bits.length; i++) {
      bits[i] = (bytes[Math.floor(i / 8)] >> (i % 8)) & 1;
    }
    return bits;
  }

  private static bytesFromBits(bits: number[]): Uint8Array {
    const out: Uint8Array = new Uint8Array(Math.floor(bits.length / 8));
    for (let i = 0; i < out.length; i++) {
      let v: number = 0;
      for (let b = 0; b < 8; b++) {
        v = v | ((bits[i * 8 + b] & 1) << b);
      }
      out[i] = v & 0xFF;
    }
    return out;
  }

  private static permute(bits: number[], table: number[]): number[] {
    const out: number[] = new Array<number>(table.length);
    for (let i = 0; i < table.length; i++) {
      out[i] = bits[table[i]] & 1;
    }
    return out;
  }

  private static concatBits(left: number[], right: number[]): number[] {
    const out: number[] = new Array<number>(left.length + right.length);
    for (let i = 0; i < left.length; i++) {
      out[i] = left[i];
    }
    for (let i = 0; i < right.length; i++) {
      out[left.length + i] = right[i];
    }
    return out;
  }

  private static rotateLeftBits(bits: number[], shift: number): number[] {
    return WakeUpV6170Crypto.concatBits(bits.slice(shift), bits.slice(0, shift));
  }

  private static subkeys(key: string): number[][] {
    const keyBytes: Uint8Array = new util.TextEncoder().encodeInto(key);
    if (keyBytes.length !== 8) {
      throw new Error('WakeUP 私有 DES 密钥长度必须为 8 字节。');
    }
    const scheduled: number[] = WakeUpV6170Crypto.permute(
      WakeUpV6170Crypto.bitsFromBytes(keyBytes), WakeUpV6170Crypto.DES_PC1);
    let left: number[] = scheduled.slice(0, 28);
    let right: number[] = scheduled.slice(28, 56);
    const out: number[][] = [];
    for (let round = 0; round < WakeUpV6170Crypto.DES_SHIFTS.length; round++) {
      const shift: number = WakeUpV6170Crypto.DES_SHIFTS[round];
      left = WakeUpV6170Crypto.rotateLeftBits(left, shift);
      right = WakeUpV6170Crypto.rotateLeftBits(right, shift);
      out.push(WakeUpV6170Crypto.permute(
        WakeUpV6170Crypto.concatBits(left, right), WakeUpV6170Crypto.DES_PC2));
    }
    return out;
  }

  private static desFunction(right: number[], subkey: number[]): number[] {
    const expanded: number[] = WakeUpV6170Crypto.permute(right, WakeUpV6170Crypto.DES_E);
    const mixed: number[] = new Array<number>(48);
    for (let i = 0; i < 48; i++) {
      mixed[i] = expanded[i] ^ subkey[i];
    }
    const output: number[] = new Array<number>(32);
    for (let box = 0; box < 8; box++) {
      const row: number = mixed[box * 6] * 2 + mixed[box * 6 + 5];
      const column: number = mixed[box * 6 + 1] * 8 + mixed[box * 6 + 2] * 4
        + mixed[box * 6 + 3] * 2 + mixed[box * 6 + 4];
      const value: number = WakeUpV6170Crypto.DES_SBOX[box][row][column];
      output[box * 4] = (value >> 3) & 1;
      output[box * 4 + 1] = (value >> 2) & 1;
      output[box * 4 + 2] = (value >> 1) & 1;
      output[box * 4 + 3] = value & 1;
    }
    return WakeUpV6170Crypto.permute(output, WakeUpV6170Crypto.DES_P);
  }

  private static desBlock(block: Uint8Array, keys: number[][]): Uint8Array {
    const bits: number[] = WakeUpV6170Crypto.permute(
      WakeUpV6170Crypto.bitsFromBytes(block), WakeUpV6170Crypto.DES_IP);
    let left: number[] = bits.slice(0, 32);
    let right: number[] = bits.slice(32, 64);
    for (let round = 0; round < keys.length; round++) {
      const subkey: number[] = keys[round];
      const mixed: number[] = WakeUpV6170Crypto.desFunction(right, subkey);
      const nextRight: number[] = new Array<number>(32);
      for (let i = 0; i < 32; i++) {
        nextRight[i] = left[i] ^ mixed[i];
      }
      left = right;
      right = nextRight;
    }
    return WakeUpV6170Crypto.bytesFromBits(
      WakeUpV6170Crypto.permute(
        WakeUpV6170Crypto.concatBits(right, left), WakeUpV6170Crypto.DES_FP));
  }

  /** 填充: 补齐到 8 的倍数(整块也补满一块), 末字节 = 填充长度。 */
  static desEncrypt(plain: string, key: string): Uint8Array {
    const source: Uint8Array = new util.TextEncoder().encodeInto(plain);
    const paddedLength: number = Math.floor(source.length / 8) * 8 + 8;
    const padded: Uint8Array = new Uint8Array(paddedLength);
    for (let i = 0; i < source.length; i++) {
      padded[i] = source[i];
    }
    padded[paddedLength - 1] = (paddedLength - source.length) & 0xFF;
    const keys: number[][] = WakeUpV6170Crypto.subkeys(key);
    const out: Uint8Array = new Uint8Array(paddedLength);
    for (let offset = 0; offset < paddedLength; offset += 8) {
      const block: Uint8Array = padded.slice(offset, offset + 8);
      const encrypted: Uint8Array = WakeUpV6170Crypto.desBlock(block, keys);
      for (let i = 0; i < 8; i++) {
        out[offset + i] = encrypted[i];
      }
    }
    return out;
  }

  static desDecrypt(cipher: Uint8Array, key: string): Uint8Array {
    if (cipher.length % 8 !== 0) {
      throw new Error('WakeUP 私有 DES 密文长度无效。');
    }
    const keys: number[][] = WakeUpV6170Crypto.subkeys(key).reverse();
    const plain: Uint8Array = new Uint8Array(cipher.length);
    for (let offset = 0; offset < cipher.length; offset += 8) {
      const block: Uint8Array = cipher.slice(offset, offset + 8);
      const decrypted: Uint8Array = WakeUpV6170Crypto.desBlock(block, keys);
      for (let i = 0; i < 8; i++) {
        plain[offset + i] = decrypted[i];
      }
    }
    const padLength: number = plain[plain.length - 1] & 0xFF;
    if (padLength < 1 || padLength > plain.length) {
      throw new Error('WakeUP 私有 DES 填充无效。');
    }
    return plain.slice(0, plain.length - padLength);
  }
}

/** 键值对 (Android Pair<String, String> 等价, ArkTS 无 Pair)。 */
export interface WakeUpKvPair {
  key: string;
  value: string;
}

/** Android ByteArray.toHexLowerString() 扩展等价。 */
export function toHexLowerString(bytes: Uint8Array): string {
  let out: string = '';
  for (let i = 0; i < bytes.length; i++) {
    const v: number = bytes[i] & 0xFF;
    const hex: string = v.toString(16);
    out += hex.length < 2 ? '0' + hex : hex;
  }
  return out;
}

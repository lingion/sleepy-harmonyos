/**
 * Sleepy 临时网页分享链接编解码器 (Sleepy Web `src/domain/share/shareLink.ts` 1:1 对称实现)。
 *
 * 线缆协议 (v1):
 *   1. 明文: 原始 sleepy-v1 正文 (UTF-8, 无 marker, 无 chk, 不含私有教务来源元数据)
 *   2. 压缩: raw DEFLATE (RFC 1951, BEST_COMPRESSION, windowBits = -15 即 nowrap)
 *   3. 加密: AES-128-GCM (12 字节随机 IV, 128-bit 认证标签, AAD = "sleepy-share-v1")
 *      密钥 = SHA-256("sleepy-web-share-v1-key")[0..15]
 *   4. 封装: [version=0x01] || [12-byte IV] || [ciphertext || 16-byte GCM tag]
 *   5. 文本编码: Base64URL (无 padding)
 *   6. 链接形态: https://sleepy.is-my.app/preview/#share=<token>
 */
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { zlib } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { CourseEntity } from '../model/ScheduleData';
import { exportRawBody, PeriodTableExport } from './SleepyNativeExporter';

export const SHARE_LINK_BASE_URL: string = 'https://sleepy.is-my.app/preview/';
export const SHARE_HASH_PREFIX: string = '#share=';
export const SHARE_FORMAT_VERSION: number = 0x01;

const IV_LENGTH: number = 12;
const GCM_TAG_BYTES: number = 16;
const MIN_ENVELOPE_BYTES: number = 1 + IV_LENGTH + GCM_TAG_BYTES;
const MAX_COMPRESSED_BYTES: number = 65536;
const MAX_DECOMPRESSED_BYTES: number = 524288;

/** raw DEFLATE 窗口位数 — 负值等价于 Android Deflater(nowrap = true) */
const RAW_DEFLATE_WINDOW_BITS: number = -15;

/** SHA-256("sleepy-web-share-v1-key")[0..15] */
const SHARE_KEY_BYTES: Uint8Array = new Uint8Array([
  0x63, 0xb5, 0xd1, 0x60,
  0x6a, 0x83, 0xe3, 0x01,
  0x0a, 0xff, 0x2c, 0x99,
  0xcf, 0x70, 0x9b, 0xc4,
]);

const SHARE_AAD_BYTES: Uint8Array = new Uint8Array([
  0x73, 0x6c, 0x65, 0x65, 0x70, 0x79, 0x2d, 0x73,
  0x68, 0x61, 0x72, 0x65, 0x2d, 0x76, 0x31,
]);

const HASH_TOKEN_REGEX: RegExp = new RegExp('^#/?share=([A-Za-z0-9_-]+={0,2})(?:&.*)?$', 'i');

/** raw DEFLATE 压缩 — 对齐 Android Deflater(BEST_COMPRESSION, nowrap = true) */
async function deflateRaw(input: Uint8Array): Promise<Uint8Array> {
  const zip: zlib.Zip = await zlib.createZip();
  const strm: zlib.ZStream = await zip.getZStream();
  strm.nextIn = input.buffer as ArrayBuffer;
  strm.availableIn = input.byteLength;

  const initStatus: zlib.ReturnStatus = await zip.deflateInit2(
    strm,
    zlib.CompressLevel.COMPRESS_LEVEL_BEST_COMPRESSION,
    zlib.CompressMethod.DEFLATED,
    RAW_DEFLATE_WINDOW_BITS,
    zlib.MemLevel.MEM_LEVEL_DEFAULT,
    zlib.CompressStrategy.COMPRESS_STRATEGY_DEFAULT_STRATEGY
  );
  if (initStatus !== zlib.ReturnStatus.OK) {
    throw new Error(`deflateInit2 failed with status ${initStatus}`);
  }

  const chunks: Uint8Array[] = [];
  let total: number = 0;
  try {
    let status: zlib.ReturnStatus = zlib.ReturnStatus.OK;
    while (status !== zlib.ReturnStatus.STREAM_END) {
      const chunk: ArrayBuffer = new ArrayBuffer(4096);
      strm.nextOut = chunk;
      strm.availableOut = 4096;
      status = await zip.deflate(strm, zlib.CompressFlushMode.FINISH);
      const produced: number = 4096 - (strm.availableOut ?? 0);
      if (produced > 0) {
        chunks.push(new Uint8Array(chunk.slice(0, produced)));
        total += produced;
      } else if (status !== zlib.ReturnStatus.STREAM_END) {
        break;
      }
    }
  } finally {
    await zip.deflateEnd(strm);
  }

  const out: Uint8Array = new Uint8Array(total);
  let offset: number = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.byteLength;
  }
  return out;
}

/** raw DEFLATE 解压 — 对齐 Android Inflater(nowrap = true)，带安全上限 */
async function inflateRaw(input: Uint8Array): Promise<Uint8Array> {
  const zip: zlib.Zip = await zlib.createZip();
  const strm: zlib.ZStream = await zip.getZStream();
  strm.nextIn = input.buffer as ArrayBuffer;
  strm.availableIn = input.byteLength;

  const initStatus: zlib.ReturnStatus = await zip.inflateInit2(strm, RAW_DEFLATE_WINDOW_BITS);
  if (initStatus !== zlib.ReturnStatus.OK) {
    throw new Error(`inflateInit2 failed with status ${initStatus}`);
  }

  const chunks: Uint8Array[] = [];
  let total: number = 0;
  try {
    let status: zlib.ReturnStatus = zlib.ReturnStatus.OK;
    while (status !== zlib.ReturnStatus.STREAM_END) {
      const chunk: ArrayBuffer = new ArrayBuffer(4096);
      strm.nextOut = chunk;
      strm.availableOut = 4096;
      status = await zip.inflate(strm, zlib.CompressFlushMode.NO_FLUSH);
      const produced: number = 4096 - (strm.availableOut ?? 0);
      if (produced > 0) {
        if (total + produced > MAX_DECOMPRESSED_BYTES) {
          throw new Error('Decompressed payload exceeds safety limit.');
        }
        chunks.push(new Uint8Array(chunk.slice(0, produced)));
        total += produced;
      } else if (status !== zlib.ReturnStatus.STREAM_END) {
        break;
      }
    }
  } finally {
    await zip.inflateEnd(strm);
  }

  const out: Uint8Array = new Uint8Array(total);
  let offset: number = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.byteLength;
  }
  return out;
}

/** Base64URL 无 padding 编码 */
function base64UrlEncode(bytes: Uint8Array): string {
  const base64: string = new util.Base64Helper().encodeToStringSync(bytes);
  return base64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/** Base64URL 解码（兼容带 padding 与标准 Base64） */
function base64UrlDecode(token: string): Uint8Array {
  let normalized: string = token.replace(/-/g, '+').replace(/_/g, '/');
  const pad: number = normalized.length % 4;
  if (pad === 2) {
    normalized += '==';
  } else if (pad === 3) {
    normalized += '=';
  }
  const decoder: util.Base64Helper = new util.Base64Helper();
  return new Uint8Array(decoder.decodeSync(normalized));
}

function utf8Encode(text: string): Uint8Array {
  const encoder: util.TextEncoder = new util.TextEncoder();
  return new Uint8Array(encoder.encodeInto(text).buffer);
}

function utf8Decode(bytes: Uint8Array): string {
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  return decoder.decodeToString(bytes);
}

/** 将 sleepy-v1 原始正文压缩加密为 Base64URL token */
export async function encodeToken(
  sleepyV1Body: string,
  iv: Uint8Array | null = null
): Promise<string> {
  const trimmed: string = sleepyV1Body.trim();
  if (!trimmed.startsWith('#sleepy-v1')) {
    throw new Error('Only #sleepy-v1 body can be encoded into a share token.');
  }
  const compressed: Uint8Array = await deflateRaw(utf8Encode(trimmed));
  if (compressed.byteLength > MAX_COMPRESSED_BYTES) {
    throw new Error('Schedule payload exceeds share link limit.');
  }

  let nonce: Uint8Array;
  if (iv !== null) {
    if (iv.byteLength !== IV_LENGTH) {
      throw new Error(`IV length must be ${IV_LENGTH} bytes.`);
    }
    nonce = new Uint8Array(iv);
  } else {
    const random: Uint8Array = new Uint8Array(
      cryptoFramework.createRandom().generateRandomSync(IV_LENGTH).data
    );
    nonce = new Uint8Array(random);
  }

  const keyGen: cryptoFramework.SymKeyGenerator =
    cryptoFramework.createSymKeyGenerator('AES128');
  const key: cryptoFramework.SymKey =
    await keyGen.convertKey({ data: SHARE_KEY_BYTES });
  const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES128|GCM|PKCS7');
  const params: cryptoFramework.GcmParamsSpec = {
    // algName 是 ParamsSpec 的「类型名」: OpenHarmony napi_utils.cpp GetParamsSpecFromNapiValue 只认
    // IvParamsSpec / GcmParamsSpec / CcmParamsSpec, 写成 'GCM' 会让 cipher.init 抛 401
    // "get napi paramsSpec failed" — 即分享网页预览链接的「复制失败」
    algName: 'GcmParamsSpec',
    iv: { data: nonce },
    aad: { data: SHARE_AAD_BYTES },
    // 加密态 authTag 由 doFinal 产出, 此处按官方示例传 16 字节空缓冲占位
    authTag: { data: new Uint8Array(GCM_TAG_BYTES) }
  };
  await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, params);

  const encrypted: cryptoFramework.DataBlob = await cipher.update({ data: compressed });
  const tag: cryptoFramework.DataBlob = await cipher.doFinal(null);
  const cipherBytes: Uint8Array = encrypted.data;
  const tagBytes: Uint8Array = tag.data;

  const envelope: Uint8Array = new Uint8Array(1 + IV_LENGTH + cipherBytes.byteLength + tagBytes.byteLength);
  envelope[0] = SHARE_FORMAT_VERSION;
  envelope.set(nonce, 1);
  envelope.set(cipherBytes, 1 + IV_LENGTH);
  envelope.set(tagBytes, 1 + IV_LENGTH + cipherBytes.byteLength);

  return base64UrlEncode(envelope);
}

/** 将 sleepy-v1 原始正文编码为完整网页预览分享链接 */
export async function encodeLink(
  sleepyV1Body: string,
  baseUrl: string = SHARE_LINK_BASE_URL,
  iv: Uint8Array | null = null
): Promise<string> {
  const token: string = await encodeToken(sleepyV1Body, iv);
  return `${baseUrl}${SHARE_HASH_PREFIX}${token}`;
}

/** 将课表直接编码为完整的网页预览分享链接 */
export async function encodeScheduleLink(
  tableName: string,
  startDate: string,
  maxWeek: number,
  nodesPerDay: number,
  timeJson: string,
  courses: CourseEntity[],
  periodTable: PeriodTableExport | null = null,
  baseUrl: string = SHARE_LINK_BASE_URL
): Promise<string> {
  const body: string = exportRawBody(
    tableName, startDate, maxWeek, nodesPerDay, timeJson, courses, periodTable
  );
  return encodeLink(body, baseUrl);
}

/** 解密并解压 Base64URL token 为原始 sleepy-v1 正文 */
export async function decodeToken(token: string): Promise<string> {
  const cleaned: string = token.trim();
  if (cleaned.length === 0) {
    throw new Error('Share token is empty.');
  }
  const envelope: Uint8Array = base64UrlDecode(cleaned);
  if (envelope.byteLength < MIN_ENVELOPE_BYTES) {
    throw new Error('Share token is truncated.');
  }
  if (envelope[0] !== SHARE_FORMAT_VERSION) {
    throw new Error(`Unsupported share token version: ${envelope[0]}`);
  }

  const nonce: Uint8Array = envelope.slice(1, 1 + IV_LENGTH);
  const ciphertext: Uint8Array = envelope.slice(1 + IV_LENGTH);
  if (ciphertext.byteLength - GCM_TAG_BYTES > MAX_COMPRESSED_BYTES) {
    throw new Error('Share token exceeds size limit.');
  }
  if (ciphertext.byteLength < GCM_TAG_BYTES) {
    throw new Error('Share token is truncated.');
  }

  const bodyBytes: Uint8Array = ciphertext.slice(0, ciphertext.byteLength - GCM_TAG_BYTES);
  const tagBytes: Uint8Array = ciphertext.slice(ciphertext.byteLength - GCM_TAG_BYTES);

  const keyGen: cryptoFramework.SymKeyGenerator =
    cryptoFramework.createSymKeyGenerator('AES128');
  const key: cryptoFramework.SymKey =
    await keyGen.convertKey({ data: SHARE_KEY_BYTES });
  const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES128|GCM|PKCS7');
  const params: cryptoFramework.GcmParamsSpec = {
    algName: 'GcmParamsSpec',
    iv: { data: nonce },
    aad: { data: SHARE_AAD_BYTES },
    authTag: { data: tagBytes }
  };
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, params);

  const decrypted: cryptoFramework.DataBlob = await cipher.update({ data: bodyBytes });
  await cipher.doFinal(null);
  const compressed: Uint8Array = decrypted.data;

  const decompressed: Uint8Array = await inflateRaw(compressed);
  const body: string = utf8Decode(decompressed);
  if (!body.trimStart().startsWith('#sleepy-v1')) {
    throw new Error('Decoded payload is not valid #sleepy-v1.');
  }
  return body;
}

/** 从完整链接或 hash 提取 share token */
export function extractToken(input: string): string | null {
  const trimmed: string = input.trim();
  const hashIdx: number = trimmed.indexOf('#');
  if (hashIdx < 0) {
    return null;
  }
  const hash: string = trimmed.substring(hashIdx);
  const match: RegExpMatchArray | null = hash.match(HASH_TOKEN_REGEX);
  if (match === null) {
    return null;
  }
  return match[1];
}

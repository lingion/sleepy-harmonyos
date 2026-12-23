/**
 * MigrationZip — .sleepybackup ZIP 容器的纯 ArkTS 读写 (无原生依赖)。
 *
 * 与 Android MigrationPackageCodec (java.util.zip) 互通:
 *   - 写出: STORE 方法, 本地头即带 CRC-32 与大小, 中央目录完整, 文件名为 UTF-8 标志位;
 *   - 读入: 以中央目录为准定位条目 (Android 写出的 DEFLATE + data descriptor 同样可读),
 *     支持 STORE 与 DEFLATE (RFC 1951 解码), 逐条校验长度与 CRC-32;
 *   - deflateRaw / inflateRawBounded 供分享链接编解码复用, 不依赖系统压缩接口;
 *   - 拒绝: 加密条目、ZIP64、以 '/' 开头或含 '..' 的条目名、重复条目、损坏的压缩流。
 */

const SIG_LOCAL_HEADER: number = 0x04034b50;
const SIG_CENTRAL_HEADER: number = 0x02014b50;
const SIG_END_OF_CENTRAL_DIR: number = 0x06054b50;
const FLAG_ENCRYPTED: number = 0x0001;
const FLAG_UTF8_NAME: number = 0x0800;
const METHOD_STORE: number = 0;
const METHOD_DEFLATE: number = 8;
const ZIP_VERSION_NEEDED: number = 20;
const MAX_ENTRY_COUNT: number = 0xFFFE;
const MAX_ENTRY_BYTES: number = 100 * 1024 * 1024;
const MAX_ARCHIVE_BYTES: number = 0x7FFFFFFF;

export class ZipEntry {
  name: string = '';
  data: Uint8Array = new Uint8Array(0);

  constructor(name: string, data: Uint8Array) {
    this.name = name;
    this.data = data;
  }
}

function buildCrcTable(): number[] {
  const table: number[] = new Array<number>(256).fill(0);
  for (let n: number = 0; n < 256; n++) {
    let c: number = n;
    for (let k: number = 0; k < 8; k++) {
      c = (c & 1) !== 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    }
    table[n] = c >>> 0;
  }
  return table;
}

const CRC_TABLE: number[] = buildCrcTable();

export function crc32(bytes: Uint8Array): number {
  let crc: number = 0xFFFFFFFF;
  for (let i: number = 0; i < bytes.length; i++) {
    crc = CRC_TABLE[(crc ^ bytes[i]) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) >>> 0;
}

export function utf8Encode(s: string): Uint8Array {
  const out: number[] = [];
  for (let i: number = 0; i < s.length; i++) {
    let code: number = s.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < s.length) {
      const next: number = s.charCodeAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (next - 0xDC00) + 0x10000;
        i++;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xC0 | (code >> 6));
      out.push(0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      out.push(0xE0 | (code >> 12));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    } else {
      out.push(0xF0 | (code >> 18));
      out.push(0x80 | ((code >> 12) & 0x3F));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    }
  }
  return new Uint8Array(out);
}

export function utf8Decode(bytes: Uint8Array): string {
  let out: string = '';
  let i: number = 0;
  while (i < bytes.length) {
    const b0: number = bytes[i];
    let codePoint: number = 0;
    let size: number = 1;
    if (b0 < 0x80) {
      codePoint = b0;
    } else if ((b0 & 0xE0) === 0xC0) {
      codePoint = b0 & 0x1F;
      size = 2;
    } else if ((b0 & 0xF0) === 0xE0) {
      codePoint = b0 & 0x0F;
      size = 3;
    } else if ((b0 & 0xF8) === 0xF0) {
      codePoint = b0 & 0x07;
      size = 4;
    }
    for (let k: number = 1; k < size; k++) {
      if (i + k >= bytes.length) break;
      codePoint = (codePoint << 6) | (bytes[i + k] & 0x3F);
    }
    i += size;
    if (codePoint > 0xFFFF) {
      const v: number = codePoint - 0x10000;
      out += String.fromCharCode(0xD800 + (v >> 10), 0xDC00 + (v & 0x3FF));
    } else {
      out += String.fromCharCode(codePoint);
    }
  }
  return out;
}

function writeU16(out: Uint8Array, at: number, v: number): void {
  out[at] = v & 0xFF;
  out[at + 1] = (v >>> 8) & 0xFF;
}

function writeU32(out: Uint8Array, at: number, v: number): void {
  out[at] = v & 0xFF;
  out[at + 1] = (v >>> 8) & 0xFF;
  out[at + 2] = (v >>> 16) & 0xFF;
  out[at + 3] = (v >>> 24) & 0xFF;
}

function readU16(b: Uint8Array, at: number): number {
  return b[at] | (b[at + 1] << 8);
}

function readU32(b: Uint8Array, at: number): number {
  return (b[at] | (b[at + 1] << 8) | (b[at + 2] << 16) | (b[at + 3] << 24)) >>> 0;
}

function dosTime(ms: number): number {
  const d: Date = new Date(ms);
  return (d.getHours() << 11) | (d.getMinutes() << 5) | (d.getSeconds() >> 1);
}

function dosDate(ms: number): number {
  const d: Date = new Date(ms);
  return ((Math.max(d.getFullYear(), 1980) - 1980) << 9) | ((d.getMonth() + 1) << 5) | d.getDate();
}

export function zipStore(entries: ZipEntry[], nowMs: number): Uint8Array {
  if (entries.length === 0 || entries.length > MAX_ENTRY_COUNT) {
    throw new Error('zip: entry count out of range');
  }
  const names: Uint8Array[] = [];
  const seen: Set<string> = new Set<string>();
  let total: number = 22;
  for (const entry of entries) {
    const nameBytes: Uint8Array = utf8Encode(entry.name);
    if (nameBytes.length === 0 || nameBytes.length > 0xFFFF) throw new Error('zip: entry name length');
    if (seen.has(entry.name)) throw new Error('zip: duplicate entry');
    if (entry.data.length > MAX_ENTRY_BYTES) throw new Error('zip: entry too large');
    seen.add(entry.name);
    names.push(nameBytes);
    total += 30 + nameBytes.length + entry.data.length + 46 + nameBytes.length;
  }
  if (total > MAX_ARCHIVE_BYTES) throw new Error('zip: archive too large');
  const out: Uint8Array = new Uint8Array(total);
  const timeValue: number = dosTime(nowMs);
  const dateValue: number = dosDate(nowMs);
  const crcs: number[] = [];
  const offsets: number[] = [];
  let pos: number = 0;
  for (let i: number = 0; i < entries.length; i++) {
    const data: Uint8Array = entries[i].data;
    const name: Uint8Array = names[i];
    const crc: number = crc32(data);
    crcs.push(crc);
    offsets.push(pos);
    writeU32(out, pos, SIG_LOCAL_HEADER);
    writeU16(out, pos + 4, ZIP_VERSION_NEEDED);
    writeU16(out, pos + 6, FLAG_UTF8_NAME);
    writeU16(out, pos + 8, METHOD_STORE);
    writeU16(out, pos + 10, timeValue);
    writeU16(out, pos + 12, dateValue);
    writeU32(out, pos + 14, crc);
    writeU32(out, pos + 18, data.length);
    writeU32(out, pos + 22, data.length);
    writeU16(out, pos + 26, name.length);
    writeU16(out, pos + 28, 0);
    out.set(name, pos + 30);
    out.set(data, pos + 30 + name.length);
    pos += 30 + name.length + data.length;
  }
  const centralStart: number = pos;
  for (let i: number = 0; i < entries.length; i++) {
    const data: Uint8Array = entries[i].data;
    const name: Uint8Array = names[i];
    writeU32(out, pos, SIG_CENTRAL_HEADER);
    writeU16(out, pos + 4, ZIP_VERSION_NEEDED);
    writeU16(out, pos + 6, ZIP_VERSION_NEEDED);
    writeU16(out, pos + 8, FLAG_UTF8_NAME);
    writeU16(out, pos + 10, METHOD_STORE);
    writeU16(out, pos + 12, timeValue);
    writeU16(out, pos + 14, dateValue);
    writeU32(out, pos + 16, crcs[i]);
    writeU32(out, pos + 20, data.length);
    writeU32(out, pos + 24, data.length);
    writeU16(out, pos + 28, name.length);
    writeU32(out, pos + 42, offsets[i]);
    out.set(name, pos + 46);
    pos += 46 + name.length;
  }
  const centralSize: number = pos - centralStart;
  writeU32(out, pos, SIG_END_OF_CENTRAL_DIR);
  writeU16(out, pos + 8, entries.length);
  writeU16(out, pos + 10, entries.length);
  writeU32(out, pos + 12, centralSize);
  writeU32(out, pos + 16, centralStart);
  return out;
}

function findEndOfCentralDir(bytes: Uint8Array): number {
  const lowest: number = Math.max(0, bytes.length - 22 - 0xFFFF);
  for (let i: number = bytes.length - 22; i >= lowest; i--) {
    if (readU32(bytes, i) === SIG_END_OF_CENTRAL_DIR) {
      const commentLen: number = readU16(bytes, i + 20);
      if (i + 22 + commentLen === bytes.length) return i;
    }
  }
  return -1;
}

function checkEntryName(name: string): void {
  if (name.length === 0 || name.startsWith('/') || name.indexOf('..') >= 0) {
    throw new Error('zip: illegal entry name');
  }
}

export function zipRead(bytes: Uint8Array): ZipEntry[] {
  const eocd: number = findEndOfCentralDir(bytes);
  if (eocd < 0) throw new Error('zip: end of central directory not found');
  const count: number = readU16(bytes, eocd + 10);
  const centralSize: number = readU32(bytes, eocd + 12);
  const centralStart: number = readU32(bytes, eocd + 16);
  if (count === 0xFFFF || centralSize === 0xFFFFFFFF || centralStart === 0xFFFFFFFF) {
    throw new Error('zip: zip64 unsupported');
  }
  if (centralStart + centralSize > eocd) throw new Error('zip: central directory out of range');
  const result: ZipEntry[] = [];
  const seen: Set<string> = new Set<string>();
  let p: number = centralStart;
  for (let k: number = 0; k < count; k++) {
    if (p + 46 > bytes.length || readU32(bytes, p) !== SIG_CENTRAL_HEADER) {
      throw new Error('zip: bad central directory header');
    }
    const flags: number = readU16(bytes, p + 8);
    const method: number = readU16(bytes, p + 10);
    const crc: number = readU32(bytes, p + 16);
    const compressedSize: number = readU32(bytes, p + 20);
    const size: number = readU32(bytes, p + 24);
    const nameLen: number = readU16(bytes, p + 28);
    const extraLen: number = readU16(bytes, p + 30);
    const commentLen: number = readU16(bytes, p + 32);
    const localOffset: number = readU32(bytes, p + 42);
    if (p + 46 + nameLen > bytes.length) throw new Error('zip: bad central directory name');
    const name: string = utf8Decode(bytes.subarray(p + 46, p + 46 + nameLen));
    p += 46 + nameLen + extraLen + commentLen;
    if ((flags & FLAG_ENCRYPTED) !== 0) throw new Error('zip: encrypted entry');
    checkEntryName(name);
    if (seen.has(name)) throw new Error('zip: duplicate entry');
    seen.add(name);
    if (name.endsWith('/')) continue;
    if (localOffset + 30 > bytes.length || readU32(bytes, localOffset) !== SIG_LOCAL_HEADER) {
      throw new Error('zip: bad local header');
    }
    const localNameLen: number = readU16(bytes, localOffset + 26);
    const localExtraLen: number = readU16(bytes, localOffset + 28);
    const dataStart: number = localOffset + 30 + localNameLen + localExtraLen;
    const dataEnd: number = dataStart + compressedSize;
    if (dataEnd > bytes.length) throw new Error('zip: entry data out of range');
    const raw: Uint8Array = new Uint8Array(bytes.subarray(dataStart, dataEnd));
    let data: Uint8Array = raw;
    if (method === METHOD_DEFLATE) {
      data = inflateRaw(raw, size);
    } else if (method !== METHOD_STORE) {
      throw new Error('zip: unsupported compression method');
    }
    if (data.length !== size || crc32(data) !== crc) throw new Error('zip: entry checksum mismatch');
    result.push(new ZipEntry(name, data));
  }
  return result;
}

const LEN_BASE: number[] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
  67, 83, 99, 115, 131, 163, 195, 227, 258];
const LEN_EXTRA: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
const DIST_BASE: number[] = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
  1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
const DIST_EXTRA: number[] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12,
  13, 13];
const CODE_LENGTH_ORDER: number[] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];
const MAX_CODE_BITS: number = 15;

class Huffman {
  count: number[] = [];
  symbol: number[] = [];

  constructor(count: number[], symbol: number[]) {
    this.count = count;
    this.symbol = symbol;
  }
}

function buildHuffman(lengths: number[], offset: number, n: number): Huffman {
  const count: number[] = new Array<number>(MAX_CODE_BITS + 1).fill(0);
  for (let s: number = 0; s < n; s++) {
    count[lengths[offset + s]]++;
  }
  let left: number = 1;
  for (let len: number = 1; len <= MAX_CODE_BITS; len++) {
    left <<= 1;
    left -= count[len];
    if (left < 0) throw new Error('zip: over-subscribed huffman code');
  }
  const offs: number[] = new Array<number>(MAX_CODE_BITS + 1).fill(0);
  for (let len: number = 1; len < MAX_CODE_BITS; len++) {
    offs[len + 1] = offs[len] + count[len];
  }
  const symbol: number[] = new Array<number>(n).fill(0);
  for (let s: number = 0; s < n; s++) {
    const len: number = lengths[offset + s];
    if (len !== 0) {
      symbol[offs[len]] = s;
      offs[len]++;
    }
  }
  return new Huffman(count, symbol);
}

function buildFixedLengthCode(): Huffman {
  const lengths: number[] = new Array<number>(288).fill(0);
  for (let s: number = 0; s < 144; s++) lengths[s] = 8;
  for (let s: number = 144; s < 256; s++) lengths[s] = 9;
  for (let s: number = 256; s < 280; s++) lengths[s] = 7;
  for (let s: number = 280; s < 288; s++) lengths[s] = 8;
  return buildHuffman(lengths, 0, 288);
}

function buildFixedDistanceCode(): Huffman {
  const lengths: number[] = new Array<number>(30).fill(5);
  return buildHuffman(lengths, 0, 30);
}

const FIXED_LENGTH_CODE: Huffman = buildFixedLengthCode();
const FIXED_DISTANCE_CODE: Huffman = buildFixedDistanceCode();

class RawInflater {
  src: Uint8Array;
  pos: number = 0;
  bitBuf: number = 0;
  bitCnt: number = 0;
  out: Uint8Array;
  outLen: number = 0;
  /** 产出上限; 超过即报错, 缓冲在上限内按需倍增 */
  limit: number;

  constructor(src: Uint8Array, initialSize: number, limit: number) {
    this.src = src;
    this.out = new Uint8Array(initialSize);
    this.limit = limit;
  }

  reserve(extra: number): void {
    const needed: number = this.outLen + extra;
    if (needed > this.limit) throw new Error('zip: inflated data exceeds declared size');
    if (needed <= this.out.length) return;
    const grown: Uint8Array = new Uint8Array(Math.min(this.limit, Math.max(needed, this.out.length * 2)));
    grown.set(this.out);
    this.out = grown;
  }

  bits(need: number): number {
    while (this.bitCnt < need) {
      if (this.pos >= this.src.length) throw new Error('zip: deflate stream truncated');
      this.bitBuf |= this.src[this.pos] << this.bitCnt;
      this.pos++;
      this.bitCnt += 8;
    }
    const value: number = this.bitBuf & ((1 << need) - 1);
    this.bitBuf >>>= need;
    this.bitCnt -= need;
    return value;
  }

  decode(h: Huffman): number {
    let code: number = 0;
    let first: number = 0;
    let index: number = 0;
    for (let len: number = 1; len <= MAX_CODE_BITS; len++) {
      code |= this.bits(1);
      const count: number = h.count[len];
      if (code - count < first) return h.symbol[index + (code - first)];
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw new Error('zip: invalid huffman code');
  }

  put(b: number): void {
    if (this.outLen >= this.out.length) this.reserve(1);
    this.out[this.outLen] = b;
    this.outLen++;
  }

  stored(): void {
    this.bitBuf = 0;
    this.bitCnt = 0;
    if (this.pos + 4 > this.src.length) throw new Error('zip: stored block truncated');
    const len: number = this.src[this.pos] | (this.src[this.pos + 1] << 8);
    const nlen: number = this.src[this.pos + 2] | (this.src[this.pos + 3] << 8);
    if ((len ^ 0xFFFF) !== nlen) throw new Error('zip: stored block length check failed');
    this.pos += 4;
    if (this.pos + len > this.src.length) throw new Error('zip: stored block truncated');
    this.reserve(len);
    this.out.set(this.src.subarray(this.pos, this.pos + len), this.outLen);
    this.outLen += len;
    this.pos += len;
  }

  codes(lit: Huffman, dist: Huffman): void {
    while (true) {
      const sym: number = this.decode(lit);
      if (sym < 256) {
        this.put(sym);
      } else if (sym === 256) {
        return;
      } else {
        const li: number = sym - 257;
        if (li >= 29) throw new Error('zip: invalid length code');
        const len: number = LEN_BASE[li] + this.bits(LEN_EXTRA[li]);
        const ds: number = this.decode(dist);
        if (ds >= 30) throw new Error('zip: invalid distance code');
        const d: number = DIST_BASE[ds] + this.bits(DIST_EXTRA[ds]);
        if (d > this.outLen) throw new Error('zip: distance too far back');
        for (let k: number = 0; k < len; k++) {
          this.put(this.out[this.outLen - d]);
        }
      }
    }
  }

  dynamic(): void {
    const nlen: number = this.bits(5) + 257;
    const ndist: number = this.bits(5) + 1;
    const ncode: number = this.bits(4) + 4;
    if (nlen > 286 || ndist > 30) throw new Error('zip: bad dynamic block counts');
    const lengths: number[] = new Array<number>(nlen + ndist).fill(0);
    for (let i: number = 0; i < ncode; i++) {
      lengths[CODE_LENGTH_ORDER[i]] = this.bits(3);
    }
    const lengthCode: Huffman = buildHuffman(lengths, 0, 19);
    lengths.fill(0);
    let index: number = 0;
    while (index < nlen + ndist) {
      const sym: number = this.decode(lengthCode);
      if (sym < 16) {
        lengths[index] = sym;
        index++;
        continue;
      }
      let value: number = 0;
      let repeat: number = 0;
      if (sym === 16) {
        if (index === 0) throw new Error('zip: repeat with no previous length');
        value = lengths[index - 1];
        repeat = 3 + this.bits(2);
      } else if (sym === 17) {
        repeat = 3 + this.bits(3);
      } else {
        repeat = 11 + this.bits(7);
      }
      if (index + repeat > nlen + ndist) throw new Error('zip: code lengths overflow');
      for (let k: number = 0; k < repeat; k++) {
        lengths[index] = value;
        index++;
      }
    }
    if (lengths[256] === 0) throw new Error('zip: missing end-of-block code');
    const lit: Huffman = buildHuffman(lengths, 0, nlen);
    const dist: Huffman = buildHuffman(lengths, nlen, ndist);
    this.codes(lit, dist);
  }

  run(): void {
    let last: number = 0;
    do {
      last = this.bits(1);
      const type: number = this.bits(2);
      if (type === 0) {
        this.stored();
      } else if (type === 1) {
        this.codes(FIXED_LENGTH_CODE, FIXED_DISTANCE_CODE);
      } else if (type === 2) {
        this.dynamic();
      } else {
        throw new Error('zip: invalid deflate block type');
      }
    } while (last === 0);
  }
}

export function inflateRaw(input: Uint8Array, expectedSize: number): Uint8Array {
  if (expectedSize < 0 || expectedSize > MAX_ENTRY_BYTES) throw new Error('zip: entry size out of range');
  const inflater: RawInflater = new RawInflater(input, expectedSize, expectedSize);
  inflater.run();
  if (inflater.outLen !== expectedSize) throw new Error('zip: inflated size mismatch');
  return inflater.out;
}

/** 解压未知长度的 raw DEFLATE 流; 产出超过 maxSize 即报错 */
export function inflateRawBounded(input: Uint8Array, maxSize: number): Uint8Array {
  const initial: number = Math.min(maxSize, Math.max(1024, input.length * 4));
  const inflater: RawInflater = new RawInflater(input, initial, maxSize);
  inflater.run();
  return inflater.out.slice(0, inflater.outLen);
}

// ── raw DEFLATE 压缩 (RFC 1951): 32K 窗口哈希链 LZ77 + 惰性匹配, 每块取动态与固定哈夫曼中较短者 ──

const WINDOW_SIZE: number = 32768;
const WINDOW_MASK: number = 32767;
const HASH_SIZE: number = 32768;
const MIN_MATCH: number = 3;
const MAX_MATCH: number = 258;
const MAX_CHAIN: number = 256;
/** 已有这么长的匹配就不再试下一位置 */
const GOOD_MATCH: number = 32;
const BLOCK_SYMBOLS: number = 16384;
const LITERAL_CODES: number = 286;
const DISTANCE_CODES: number = 30;
const END_OF_BLOCK: number = 256;

function buildLengthSymbols(): number[] {
  const table: number[] = new Array<number>(MAX_MATCH + 1).fill(0);
  for (let i: number = 0; i < LEN_BASE.length; i++) {
    for (let len: number = LEN_BASE[i]; len <= MAX_MATCH; len++) table[len] = i;
  }
  return table;
}

const LENGTH_SYMBOL: number[] = buildLengthSymbols();

function distanceSymbol(distance: number): number {
  let low: number = 0;
  let high: number = DISTANCE_CODES - 1;
  while (low < high) {
    const mid: number = (low + high + 1) >> 1;
    if (DIST_BASE[mid] <= distance) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return low;
}

class BitWriter {
  out: Uint8Array = new Uint8Array(4096);
  len: number = 0;
  bitBuf: number = 0;
  bitCnt: number = 0;

  /** 低位先写; count 不超过 16 */
  bits(value: number, count: number): void {
    this.bitBuf |= value << this.bitCnt;
    this.bitCnt += count;
    while (this.bitCnt >= 8) {
      this.push(this.bitBuf & 0xFF);
      this.bitBuf >>>= 8;
      this.bitCnt -= 8;
    }
  }

  push(b: number): void {
    if (this.len >= this.out.length) {
      const grown: Uint8Array = new Uint8Array(this.out.length * 2);
      grown.set(this.out);
      this.out = grown;
    }
    this.out[this.len] = b;
    this.len++;
  }

  finish(): Uint8Array {
    if (this.bitCnt > 0) this.push(this.bitBuf & 0xFF);
    return this.out.slice(0, this.len);
  }
}

/** 由码长生成规范哈夫曼码; DEFLATE 的码字高位先写, 这里直接存反转后的值 */
class HuffmanEncoder {
  lengths: number[];
  codes: number[];

  constructor(lengths: number[]) {
    this.lengths = lengths;
    this.codes = new Array<number>(lengths.length).fill(0);
    const count: number[] = new Array<number>(MAX_CODE_BITS + 1).fill(0);
    for (let s: number = 0; s < lengths.length; s++) {
      if (lengths[s] > 0) count[lengths[s]]++;
    }
    const next: number[] = new Array<number>(MAX_CODE_BITS + 1).fill(0);
    let code: number = 0;
    for (let len: number = 1; len <= MAX_CODE_BITS; len++) {
      code = (code + count[len - 1]) << 1;
      next[len] = code;
    }
    for (let s: number = 0; s < lengths.length; s++) {
      const len: number = lengths[s];
      if (len === 0) continue;
      let value: number = next[len];
      next[len]++;
      let reversed: number = 0;
      for (let k: number = 0; k < len; k++) {
        reversed = (reversed << 1) | (value & 1);
        value >>= 1;
      }
      this.codes[s] = reversed;
    }
  }

  write(w: BitWriter, symbol: number): void {
    w.bits(this.codes[symbol], this.lengths[symbol]);
  }
}

/** 按频次求限长码长; 超出上限时压平频次重算。至少保证两个符号有码, 满足完整码要求 */
function huffmanLengths(frequency: number[], maxBits: number): number[] {
  const n: number = frequency.length;
  const freq: number[] = frequency.slice();
  let used: number = 0;
  for (let s: number = 0; s < n; s++) {
    if (freq[s] > 0) used++;
  }
  for (let s: number = 0; s < n && used < 2; s++) {
    if (freq[s] === 0) {
      freq[s] = 1;
      used++;
    }
  }
  while (true) {
    const leaves: number[] = [];
    for (let s: number = 0; s < n; s++) {
      if (freq[s] > 0) leaves.push(s);
    }
    leaves.sort((a: number, b: number): number => freq[a] !== freq[b] ? freq[a] - freq[b] : a - b);
    // 双队列合并: 叶子已排序, 内部节点按生成顺序天然有序
    const total: number = leaves.length * 2 - 1;
    const weight: number[] = new Array<number>(total).fill(0);
    const parent: number[] = new Array<number>(total).fill(0);
    for (let i: number = 0; i < leaves.length; i++) weight[i] = freq[leaves[i]];
    let leaf: number = 0;
    let inner: number = leaves.length;
    for (let node: number = leaves.length; node < total; node++) {
      for (let k: number = 0; k < 2; k++) {
        let pick: number = 0;
        if (leaf < leaves.length && (inner >= node || weight[leaf] <= weight[inner])) {
          pick = leaf;
          leaf++;
        } else {
          pick = inner;
          inner++;
        }
        weight[node] += weight[pick];
        parent[pick] = node;
      }
    }
    const depth: number[] = new Array<number>(total).fill(0);
    let deepest: number = 0;
    for (let node: number = total - 2; node >= 0; node--) {
      depth[node] = depth[parent[node]] + 1;
      if (depth[node] > deepest) deepest = depth[node];
    }
    if (deepest <= maxBits) {
      const lengths: number[] = new Array<number>(n).fill(0);
      for (let i: number = 0; i < leaves.length; i++) lengths[leaves[i]] = depth[i];
      return lengths;
    }
    for (let s: number = 0; s < n; s++) {
      if (freq[s] > 0) freq[s] = (freq[s] >> 1) + 1;
    }
  }
}

function buildFixedLiteralEncoder(): HuffmanEncoder {
  const lengths: number[] = new Array<number>(288).fill(8);
  for (let s: number = 144; s < 256; s++) lengths[s] = 9;
  for (let s: number = 256; s < 280; s++) lengths[s] = 7;
  return new HuffmanEncoder(lengths);
}

const FIXED_LITERAL_ENCODER: HuffmanEncoder = buildFixedLiteralEncoder();
const FIXED_DISTANCE_ENCODER: HuffmanEncoder = new HuffmanEncoder(new Array<number>(DISTANCE_CODES).fill(5));

class BlockEncoder {
  w: BitWriter;
  /** 字面量存字节值, 匹配存匹配长度 */
  values: number[] = [];
  /** 0 表示字面量, 否则为匹配距离 */
  distances: number[] = [];
  litFreq: number[] = new Array<number>(LITERAL_CODES).fill(0);
  distFreq: number[] = new Array<number>(DISTANCE_CODES).fill(0);

  constructor(w: BitWriter) {
    this.w = w;
  }

  literal(b: number): void {
    this.values.push(b);
    this.distances.push(0);
    this.litFreq[b]++;
  }

  match(length: number, distance: number): void {
    this.values.push(length);
    this.distances.push(distance);
    this.litFreq[257 + LENGTH_SYMBOL[length]]++;
    this.distFreq[distanceSymbol(distance)]++;
  }

  /** 码字与附加位的总位数, 不含块头 */
  cost(lit: HuffmanEncoder, dist: HuffmanEncoder): number {
    let total: number = 0;
    for (let s: number = 0; s < LITERAL_CODES; s++) {
      total += this.litFreq[s] * (lit.lengths[s] + (s > END_OF_BLOCK ? LEN_EXTRA[s - 257] : 0));
    }
    for (let s: number = 0; s < DISTANCE_CODES; s++) {
      total += this.distFreq[s] * (dist.lengths[s] + DIST_EXTRA[s]);
    }
    return total;
  }

  flush(last: boolean): void {
    this.litFreq[END_OF_BLOCK]++;
    const lit: HuffmanEncoder = new HuffmanEncoder(huffmanLengths(this.litFreq, MAX_CODE_BITS));
    const dist: HuffmanEncoder = new HuffmanEncoder(huffmanLengths(this.distFreq, MAX_CODE_BITS));
    let nlit: number = LITERAL_CODES;
    while (nlit > 257 && lit.lengths[nlit - 1] === 0) nlit--;
    let ndist: number = DISTANCE_CODES;
    while (ndist > 1 && dist.lengths[ndist - 1] === 0) ndist--;

    // 码长序列游程编码: 16 重复前值, 17/18 重复零
    const all: number[] = lit.lengths.slice(0, nlit).concat(dist.lengths.slice(0, ndist));
    const symbols: number[] = [];
    const extras: number[] = [];
    const clFreq: number[] = new Array<number>(19).fill(0);
    let i: number = 0;
    while (i < all.length) {
      const value: number = all[i];
      let run: number = 1;
      while (i + run < all.length && all[i + run] === value) run++;
      let symbol: number = value;
      let extra: number = 0;
      let taken: number = 1;
      if (value === 0 && run >= 11) {
        taken = Math.min(run, 138);
        symbol = 18;
        extra = taken - 11;
      } else if (value === 0 && run >= 3) {
        taken = run;
        symbol = 17;
        extra = taken - 3;
      } else if (i > 0 && all[i - 1] === value && run >= 3) {
        taken = Math.min(run, 6);
        symbol = 16;
        extra = taken - 3;
      }
      symbols.push(symbol);
      extras.push(extra);
      clFreq[symbol]++;
      i += taken;
    }
    const cl: HuffmanEncoder = new HuffmanEncoder(huffmanLengths(clFreq, 7));
    let ncl: number = 19;
    while (ncl > 4 && cl.lengths[CODE_LENGTH_ORDER[ncl - 1]] === 0) ncl--;

    let dynamicBits: number = 14 + ncl * 3 + this.cost(lit, dist);
    for (let k: number = 0; k < symbols.length; k++) {
      dynamicBits += cl.lengths[symbols[k]] + BlockEncoder.repeatBits(symbols[k]);
    }

    this.w.bits(last ? 1 : 0, 1);
    if (dynamicBits < this.cost(FIXED_LITERAL_ENCODER, FIXED_DISTANCE_ENCODER)) {
      this.w.bits(2, 2);
      this.w.bits(nlit - 257, 5);
      this.w.bits(ndist - 1, 5);
      this.w.bits(ncl - 4, 4);
      for (let k: number = 0; k < ncl; k++) this.w.bits(cl.lengths[CODE_LENGTH_ORDER[k]], 3);
      for (let k: number = 0; k < symbols.length; k++) {
        cl.write(this.w, symbols[k]);
        this.w.bits(extras[k], BlockEncoder.repeatBits(symbols[k]));
      }
      this.body(lit, dist);
    } else {
      this.w.bits(1, 2);
      this.body(FIXED_LITERAL_ENCODER, FIXED_DISTANCE_ENCODER);
    }
    this.values = [];
    this.distances = [];
    this.litFreq.fill(0);
    this.distFreq.fill(0);
  }

  private body(lit: HuffmanEncoder, dist: HuffmanEncoder): void {
    for (let i: number = 0; i < this.values.length; i++) {
      const value: number = this.values[i];
      const distance: number = this.distances[i];
      if (distance === 0) {
        lit.write(this.w, value);
        continue;
      }
      const ls: number = LENGTH_SYMBOL[value];
      lit.write(this.w, 257 + ls);
      this.w.bits(value - LEN_BASE[ls], LEN_EXTRA[ls]);
      const ds: number = distanceSymbol(distance);
      dist.write(this.w, ds);
      this.w.bits(distance - DIST_BASE[ds], DIST_EXTRA[ds]);
    }
    lit.write(this.w, END_OF_BLOCK);
  }

  private static repeatBits(symbol: number): number {
    if (symbol === 16) return 2;
    if (symbol === 17) return 3;
    return symbol === 18 ? 7 : 0;
  }
}

class MatchFinder {
  src: Uint8Array;
  head: Int32Array = new Int32Array(HASH_SIZE).fill(-1);
  prev: Int32Array = new Int32Array(WINDOW_SIZE);
  length: number = 0;
  distance: number = 0;

  constructor(src: Uint8Array) {
    this.src = src;
  }

  private hash(at: number): number {
    return ((this.src[at] << 10) ^ (this.src[at + 1] << 5) ^ this.src[at + 2]) & (HASH_SIZE - 1);
  }

  insert(at: number): void {
    if (at + MIN_MATCH > this.src.length) return;
    const h: number = this.hash(at);
    this.prev[at & WINDOW_MASK] = this.head[h];
    this.head[h] = at;
  }

  /** 在插入 at 之前调用; 结果写入 length 与 distance, 没有匹配时 length 为 0 */
  find(at: number): void {
    this.length = 0;
    this.distance = 0;
    const limit: number = Math.min(MAX_MATCH, this.src.length - at);
    if (limit < MIN_MATCH) return;
    let candidate: number = this.head[this.hash(at)];
    let best: number = MIN_MATCH - 1;
    for (let chain: number = 0; chain < MAX_CHAIN && candidate >= 0 && at - candidate < WINDOW_SIZE; chain++) {
      if (this.src[candidate + best] === this.src[at + best] && this.src[candidate] === this.src[at]) {
        let len: number = 0;
        while (len < limit && this.src[candidate + len] === this.src[at + len]) len++;
        if (len > best) {
          best = len;
          this.length = len;
          this.distance = at - candidate;
          if (len === limit) return;
        }
      }
      candidate = this.prev[candidate & WINDOW_MASK];
    }
  }
}

/** 压缩成 raw DEFLATE 流, 任何标准 inflate (windowBits 为 -15) 都能解开 */
export function deflateRaw(input: Uint8Array): Uint8Array {
  const w: BitWriter = new BitWriter();
  const block: BlockEncoder = new BlockEncoder(w);
  const finder: MatchFinder = new MatchFinder(input);
  let at: number = 0;
  finder.find(0);
  let length: number = finder.length;
  let distance: number = finder.distance;
  while (at < input.length) {
    finder.insert(at);
    // 惰性匹配: 下一位置能匹配得更长时, 当前字节改按字面量写出
    const settled: boolean = length >= GOOD_MATCH;
    if (!settled) finder.find(at + 1);
    if (!settled && (length < MIN_MATCH || finder.length > length)) {
      block.literal(input[at]);
      at++;
      length = finder.length;
      distance = finder.distance;
    } else {
      block.match(length, distance);
      for (let k: number = 1; k < length; k++) finder.insert(at + k);
      at += length;
      finder.find(at);
      length = finder.length;
      distance = finder.distance;
    }
    if (block.values.length >= BLOCK_SYMBOLS && at < input.length) block.flush(false);
  }
  block.flush(true);
  return w.finish();
}

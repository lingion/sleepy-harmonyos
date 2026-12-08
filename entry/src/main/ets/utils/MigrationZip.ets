/**
 * MigrationZip — .sleepybackup ZIP 容器的纯 ArkTS 读写 (无原生依赖)。
 *
 * 与 Android MigrationPackageCodec (java.util.zip) 互通:
 *   - 写出: STORE 方法, 本地头即带 CRC-32 与大小, 中央目录完整, 文件名为 UTF-8 标志位;
 *   - 读入: 以中央目录为准定位条目 (Android 写出的 DEFLATE + data descriptor 同样可读),
 *     支持 STORE 与 DEFLATE (RFC 1951 解码), 逐条校验长度与 CRC-32;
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

  constructor(src: Uint8Array, outSize: number) {
    this.src = src;
    this.out = new Uint8Array(outSize);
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
    if (this.outLen >= this.out.length) throw new Error('zip: inflated data exceeds declared size');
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
    if (this.outLen + len > this.out.length) throw new Error('zip: inflated data exceeds declared size');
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
  const inflater: RawInflater = new RawInflater(input, expectedSize);
  inflater.run();
  if (inflater.outLen !== expectedSize) throw new Error('zip: inflated size mismatch');
  return inflater.out;
}

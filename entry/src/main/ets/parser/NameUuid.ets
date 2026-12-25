/**
 * NameUuid — 名称型 UUID (版本 3), 与 Android `UUID.nameUUIDFromBytes` 逐字节一致。
 * 纯 ArkTS 的 MD5: 解析器是纯逻辑, 不引入系统加解密接口。
 */
import { utf8Encode } from '../utils/MigrationZip';

const SHIFTS: number[] = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];

function md5(input: Uint8Array): Uint8Array {
  const total: number = (((input.length + 8) >>> 6) + 1) * 64;
  const data: Uint8Array = new Uint8Array(total);
  data.set(input);
  data[input.length] = 0x80;
  const bits: number = input.length * 8;
  for (let i: number = 0; i < 4; i++) {
    data[total - 8 + i] = (bits >>> (8 * i)) & 0xff;
  }
  const state: number[] = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476];
  for (let offset: number = 0; offset < total; offset += 64) {
    let a: number = state[0];
    let b: number = state[1];
    let c: number = state[2];
    let d: number = state[3];
    for (let i: number = 0; i < 64; i++) {
      const round: number = i >>> 4;
      let f: number = 0;
      let g: number = 0;
      if (round === 0) {
        f = (b & c) | (~b & d);
        g = i;
      } else if (round === 1) {
        f = (d & b) | (~d & c);
        g = (5 * i + 1) % 16;
      } else if (round === 2) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | ~d);
        g = (7 * i) % 16;
      }
      const at: number = offset + g * 4;
      const word: number = data[at] | (data[at + 1] << 8) | (data[at + 2] << 16) | (data[at + 3] << 24);
      const k: number = Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296);
      const sum: number = (a + f + k + word) | 0;
      const shift: number = SHIFTS[round * 4 + (i % 4)];
      const next: number = (b + ((sum << shift) | (sum >>> (32 - shift)))) | 0;
      a = d;
      d = c;
      c = b;
      b = next;
    }
    state[0] = (state[0] + a) | 0;
    state[1] = (state[1] + b) | 0;
    state[2] = (state[2] + c) | 0;
    state[3] = (state[3] + d) | 0;
  }
  const out: Uint8Array = new Uint8Array(16);
  for (let i: number = 0; i < 16; i++) {
    out[i] = (state[i >>> 2] >>> (8 * (i % 4))) & 0xff;
  }
  return out;
}

export function nameUuidV3(name: string): string {
  const bytes: Uint8Array = md5(utf8Encode(name));
  bytes[6] = (bytes[6] & 0x0f) | 0x30;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  let hex: string = '';
  for (let i: number = 0; i < bytes.length; i++) {
    hex += bytes[i].toString(16).padStart(2, '0');
  }
  return `${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-` +
    `${hex.substring(16, 20)}-${hex.substring(20)}`;
}

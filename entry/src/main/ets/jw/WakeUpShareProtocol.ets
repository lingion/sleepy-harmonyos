import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { WakeUpV6170Crypto, WakeUpKvPair } from './WakeUpV6170Crypto';
import { SourcePeriodRow } from './JwExplicitScheduleBounds';
import { jsonContent } from './JwParserSupport';

/**
 * 对应 Android data/jw/WakeUpShareProtocol.kt。
 * WakeUp 课程表分享口令协议 v6.1.70 — 拾光 GLOBAL_TOOLS/wake_up.js 的移植实现。
 *
 * 出处: shiguang_warehouse `schools/resources/GLOBAL_TOOLS/wake_up.js`（致谢见许可页）。
 * 常量冻结自 WakeUP v6.1.70 官渠 APK 提取的公开协议参数（厂商公开常量, 非用户凭证）。
 * 口令、签名与 token 不落日志。
 *
 * 纯函数层 — 与 vendor JS 的逐字节等价由金标向量锁定; 网络层在 WakeUpShareClient。
 */

/** vendor WAKEUP_V6170 逐字冻结 (Android data class Constants)。 */
export interface WakeUpProtocolConstants {
  host: string;
  antispamPath: string;
  sharePath: string;
  packageName: string;
  versionName: string;
  versionCode: number;
  channel: string;
  publicToken: string;
  signatureMd5: string;
  magic: string;
  signAKey: string;
  keySalt: string;
}

export const WAKEUP_V6170: WakeUpProtocolConstants = {
  // 2026-10-28 对真实服务端活体实测: 6.6.2 版 APK 逆向确认证书未变(signatureMd5 相同)、
  // signAKey/keySalt 仍明文在 libbaseutil.so rodata(magic 移入 native, JS 层不再显式);
  // 服务端不校验版本新旧——vc=450 与 vc=552/6.6.2 均返回 errNo=0, 且本常量组完整签名链
  // 被当前服务端接受(离线逐字节重放 + 直连双模式活体验证)。
  // 故不另开 V662 常量组。
  host: 'https://api.wakeup.fun',
  antispamPath: '/pluto/app/antispam',
  sharePath: '/share_schedule/getv2',
  packageName: 'com.suda.yzune.wakeupschedule',
  versionName: '6.1.70',
  versionCode: 450,
  channel: '100271a',
  publicToken: '1_XPXQH3c5HRPtFHkSwi3sCCURmT25QfxM',
  signatureMd5: '318c6d4f74655d4f032fb0466bcfdfbc',
  magic: '8&%d*',
  signAKey: '@fG2SuLA',
  keySalt: '@#AIjd83#@6B',
};

/** vendor WAKEUP_DEVICE_DEFAULTS; androidId 为默认伪装值, 可被调用方替换。 */
export interface WakeUpDevice {
  androidId: string;
  sdk: string;
  device: string;
  brand: string;
  screensize: string;
  abis: string;
  appBit: string;
  appId: string;
  downloadType: string;
  nt: string;
  province: string;
  city: string;
  area: string;
  deviceId: string;
  operatorid: string;
  adid: string;
  did: string;
  cuid: string;
}

function deviceWithDefaults(androidId: string, adid: string, did: string, cuid: string): WakeUpDevice {
  const device: WakeUpDevice = {
    androidId: androidId,
    sdk: '35',
    device: 'Pixel 7',
    brand: 'google',
    screensize: '1080x2400',
    abis: 'arm64-v8a',
    appBit: '64',
    appId: 'wakeup',
    downloadType: '1',
    nt: 'wifi',
    province: '',
    city: '',
    area: '',
    deviceId: '',
    operatorid: '',
    adid: adid,
    did: did,
    cuid: cuid,
  };
  return device;
}

/** vendor wakeupCreateDevice: adid 缺省时由 androidId 推导, cuid 恒由 androidId 推导。 */
export function wakeUpCreateDevice(androidId: string = '0000000000000000', adid: string = '',
  did: string = ''): WakeUpDevice {
  const effectiveAdid: string = adid.length === 0 ? wakeUpAdidFromAndroidId(androidId) : adid;
  return deviceWithDefaults(androidId, effectiveAdid, did, wakeUpCuidFromAndroidId(androidId));
}

function wakeUpCuidFromAndroidId(androidId: string): string {
  return WakeUpV6170Crypto.md5Upper('com.baidu$' + androidId) + '|0';
}

/** vendor wakeupAdidFromAndroidId: md5 前 16 hex XOR 后 16, 拼 8 位校验和到 md5 全文后。 */
function wakeUpAdidFromAndroidId(androidId: string): string {
  const prefix: string = WakeUpV6170Crypto.md5Hex('alpha.beta$' + androidId);
  const leftHex: string = prefix.substring(0, 16);
  const rightHex: string = prefix.substring(16);
  let foldedHex: string = '';
  for (let i = 0; i < 16; i++) {
    const digit: number = (parseInt(leftHex.charAt(i), 16) ^ parseInt(rightHex.charAt(i), 16)) & 0xF;
    foldedHex += digit.toString(16);
  }
  const high: number = parseInt(foldedHex.substring(0, 8), 16);
  const low: number = parseInt(foldedHex.substring(8), 16);
  const checksum: number = ((high >>> 0) ^ low) >>> 0;
  return prefix + checksum.toString(16).padStart(8, '0');
}

export const WAKEUP_KEY_PATTERN_SRC: string = '^[A-Za-z0-9_-]{8,200}$';
export const WAKEUP_KEY_PATTERN: RegExp = new RegExp(WAKEUP_KEY_PATTERN_SRC);

const LABELLED_PATTERN: RegExp = new RegExp('分享口令(?:为)?\\s*[「“\"]?\\s*([A-Za-z0-9_-]{1,200})\\s*[」”\"]?');
const QUOTED_PATTERN: RegExp = new RegExp('[「“\"]\\s*([A-Za-z0-9_-]{8,200})\\s*[」”\"]');
const BARE_PATTERN_GLOBAL: RegExp = new RegExp('[A-Za-z0-9_-]{8,200}', 'g');

/** kotlinx contentOrNull + 非空过滤: 原始串内容, 空/复杂类型/JSON null → null。 */
export function contentOrNullSafe(value: Object | undefined | null): string | null {
  const content: string | null = value === undefined || value === null
    ? null : jsonContent(value as Object);
  if (content === null || content.length === 0) {
    return null;
  }
  return content;
}

/** kotlinx JsonPrimitive.intOrNull: 整数数字或全串数字字符串。 */
export function primitiveIntOrNull(value: Object | undefined | null): number | null {
  if (value === undefined || value === null) {
    return null;
  }
  if (typeof value === 'number') {
    const n: number = value as number;
    return Number.isInteger(n) ? n : null;
  }
  if (typeof value === 'string') {
    return strictIntOrNull(value as string);
  }
  return null;
}

/** Kotlin String.toIntOrNull 严格形态。 */
export function strictIntOrNull(text: string): number | null {
  const re: RegExp = new RegExp('^[0-9]+$');
  if (!re.test(text)) {
    return null;
  }
  const parsed: number = Number(text);
  return isNaN(parsed) ? null : parsed;
}

export class WakeUpShareProtocol {
  private constructor() {
  }

  /** vendor validateKey: 合法返回 null, 否则返回错误文案。 */
  static validateKey(input: string | null): string | null {
    const key: string = WakeUpShareProtocol.extractKeyFromText(input);
    if (key.length === 0) {
      return '输入不能为空！';
    }
    if (!WAKEUP_KEY_PATTERN.test(key)) {
      return '未检测到有效的 WakeUP 分享口令，请粘贴完整分享文本或口令。';
    }
    return null;
  }

  /** vendor extractKeyFromText 三分支: labelled → quoted → 最后一个裸候选。 */
  static extractKeyFromText(value: string | null): string {
    const text: string = value === null ? '' : value.trim();
    if (text.length === 0) {
      return '';
    }
    const labelled: RegExpExecArray | null = LABELLED_PATTERN.exec(text);
    if (labelled !== null && labelled.length > 1) {
      return labelled[1];
    }
    const quoted: RegExpExecArray | null = QUOTED_PATTERN.exec(text);
    if (quoted !== null && quoted.length > 1) {
      return quoted[1];
    }
    const matches: RegExpMatchArray[] = Array.from(text.matchAll(BARE_PATTERN_GLOBAL));
    if (matches.length > 0) {
      return matches[matches.length - 1][0];
    }
    return text;
  }

  static cuidFromAndroidId(androidId: string): string {
    return wakeUpCuidFromAndroidId(androidId);
  }

  static adidFromAndroidId(androidId: string): string {
    return wakeUpAdidFromAndroidId(androidId);
  }

  static readonly RAND10_ALPHABET: string =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

  /** vendor wakeupGenerateRand10 (SecureRandom 模 62; 模偏差与 vendor byte%62 同构)。 */
  static generateRand10(): string {
    const random: cryptoFramework.Random = cryptoFramework.createRandom();
    const blob: cryptoFramework.DataBlob = random.generateRandomSync(10);
    const bytes: Uint8Array = blob.data;
    let out: string = '';
    for (let i = 0; i < 10; i++) {
      out += WakeUpShareProtocol.RAND10_ALPHABET.charAt((bytes[i] & 0xFF)
        % WakeUpShareProtocol.RAND10_ALPHABET.length);
    }
    return out;
  }

  static makeCommonParams(device: WakeUpDevice,
    constants: WakeUpProtocolConstants = WAKEUP_V6170): WakeUpKvPair[] {
    const params: WakeUpKvPair[] = [
      { key: 'area', value: device.area },
      { key: 'screensize', value: device.screensize },
      { key: 'cuid', value: device.cuid },
      { key: 'os', value: 'android' },
      { key: 'city', value: device.city },
      { key: 'abis', value: device.abis },
      { key: 'channel', value: constants.channel },
      { key: 'appBit', value: device.appBit },
      { key: 'vc', value: String(constants.versionCode) },
      { key: 'deviceId', value: device.deviceId },
      { key: 'token', value: constants.publicToken },
      { key: 'adid', value: device.adid },
      { key: 'province', value: device.province },
      { key: 'pkgName', value: constants.packageName },
      { key: 'appId', value: device.appId },
      { key: 'download_type', value: device.downloadType },
      { key: 'vcname', value: constants.versionName },
      { key: 'sdk', value: device.sdk },
      { key: 'device', value: device.device },
      { key: 'brand', value: device.brand },
      { key: 'operatorid', value: device.operatorid },
    ];
    return params;
  }

  /** vendor wakeupMakeSignA: 返回 signA 与生成它的 rand10(token 校验要用同一 rand10)。 */
  static makeSignA(cuid: string, rand10: string = WakeUpShareProtocol.generateRand10(),
    constants: WakeUpProtocolConstants = WAKEUP_V6170): WakeUpSignAPair {
    const plain: string = constants.magic + '##' + rand10 + '##' + constants.signatureMd5 + '##' + cuid;
    const signA: string = WakeUpV6170Crypto.nativeHexEncode(
      WakeUpV6170Crypto.desEncrypt(plain, constants.signAKey));
    const pair: WakeUpSignAPair = { signA: signA, rand10: rand10 };
    return pair;
  }

  /** vendor wakeupTokenFromSignB: DES 解密后前 10 字符必须等于 rand10, token = text[12..21]。 */
  static tokenFromSignB(signB: string, rand10: string): string {
    const plain: Uint8Array = WakeUpV6170Crypto.desDecrypt(
      WakeUpV6170Crypto.nativeHexDecode(signB), rand10.substring(0, 5) + '#G4');
    const text: string = WakeUpV6170Crypto.bytesToLatin1(plain);
    if (text.length < 22 || text.substring(0, 10) !== rand10) {
      throw new Error('WakeUP antispam token 校验失败。');
    }
    return text.substring(12, 22);
  }

  /** vendor wakeupGetRc4Key — 变形链逐字移植: 17+反/15-17/前15反、首尾交换 3 次、拼 md5(自身)、前 60 位对折交换。 */
  static getRc4Key(token: string, constants: WakeUpProtocolConstants = WAKEUP_V6170): string {
    const first: string = WakeUpV6170Crypto.md5Hex(constants.keySalt);
    const second: string = WakeUpV6170Crypto.md5Hex(String(constants.versionCode));
    const raw: string = WakeUpV6170Crypto.md5Hex('[' + token + ']@');
    const reversed: string = WakeUpShareProtocol.reverseString(raw.substring(17))
      + raw.substring(15, 17)
      + WakeUpShareProtocol.reverseString(raw.substring(0, 15));
    const joined: string = first + second + reversed;
    const swappedHead: string = WakeUpShareProtocol.swapEnds(joined, 3);
    const output: string = WakeUpShareProtocol.swapEnds(
      swappedHead + WakeUpV6170Crypto.md5Hex(swappedHead), 60);
    return output;
  }

  private static reverseString(value: string): string {
    return value.split('').reverse().join('');
  }

  /** 前 i 个字符与对称尾部字符逐对交换。 */
  private static swapEnds(value: string, count: number): string {
    const chars: string[] = value.split('');
    for (let i = 0; i < count; i++) {
      const right: number = chars.length - 1 - i;
      const tmp: string = chars[i];
      chars[i] = chars[right];
      chars[right] = tmp;
    }
    return chars.join('');
  }

  /** vendor wakeupGetSign。 */
  static getSign(base64Params: string, token: string,
    constants: WakeUpProtocolConstants = WAKEUP_V6170): string {
    return WakeUpV6170Crypto.md5Hex(
      constants.magic + '[' + WakeUpV6170Crypto.md5Hex(token) + ']@' + base64Params);
  }

  /** vendor wakeupBuildShareRequest 的排序签名串(独立暴露以便向量锁定)。 */
  static signBase64(dataValue: string, commonParams: WakeUpKvPair[], did: string, nt: string,
    serverTime: number, kakorr: number): string {
    const items: string[] = [];
    items.push('data=' + dataValue);
    for (const pair of commonParams) {
      items.push(pair.key + '=' + pair.value);
    }
    if (did.length > 0) {
      items.push('did=' + did);
    }
    items.push('nt=' + nt);
    items.push('_t_=' + String(serverTime));
    items.push('kakorrhaphiophobia=' + String(kakorr));
    // JS Array.prototype.sort 默认按 UTF-16 码元序 — Kotlin char.code 序与之等价的子集(ASCII 键值)
    items.sort();
    const joined: string = items.join('');
    return WakeUpV6170Crypto.bytesToBase64(new util.TextEncoder().encodeInto(joined));
  }

  /** vendor wakeupBuildShareRequest: nowMs 注入以便向量回归可复现。 */
  static buildShareRequest(code: string, token: string, device: WakeUpDevice,
    commonParams: WakeUpKvPair[], nowMs: number = Date.now(),
    constants: WakeUpProtocolConstants = WAKEUP_V6170): WakeUpShareRequest {
    const rc4Key: string = WakeUpShareProtocol.getRc4Key(token, constants);
    const dataValue: string = WakeUpV6170Crypto.bytesToBase64(
      WakeUpV6170Crypto.rc4('key=' + WakeUpV6170Crypto.androidQuote(code), rc4Key));
    const serverTime: number = Math.floor(nowMs / 1000);
    const sign: string = WakeUpShareProtocol.getSign(
      WakeUpShareProtocol.signBase64(dataValue, commonParams, device.did, device.nt,
        serverTime, nowMs),
      token, constants);
    const bodyItems: WakeUpKvPair[] = [];
    bodyItems.push({ key: 'data', value: dataValue });
    for (const pair of commonParams) {
      bodyItems.push(pair);
    }
    if (device.did.length > 0) {
      bodyItems.push({ key: 'did', value: device.did });
    }
    bodyItems.push({ key: 'nt', value: device.nt });
    const body: string = '&' + WakeUpV6170Crypto.formEncode(bodyItems)
      + '&sign=' + sign
      + '&_t_=' + String(serverTime)
      + '&kakorrhaphiophobia=' + String(nowMs);
    const request: WakeUpShareRequest = { rc4Key: rc4Key, body: body };
    return request;
  }

  /** vendor wakeupAntispamBody。 */
  static antispamBody(signA: string, commonParams: WakeUpKvPair[]): string {
    const items: WakeUpKvPair[] = [];
    items.push({ key: 'data', value: signA });
    for (const pair of commonParams) {
      items.push(pair);
    }
    return WakeUpV6170Crypto.formEncode(items) + '&';
  }

  /** vendor wakeupExtractSignB 的容错取串(仅非空字符串字段命中; 数字/对象/null 走降级)。 */
  static extractSignB(root: Object | null): string {
    if (root === null || typeof root !== 'object' || Array.isArray(root)) {
      return '';
    }
    const obj: Record<string, Object> = root as Record<string, Object>;
    const direct: string | null = contentOrNullSafe(obj['data']);
    if (direct !== null) {
      return direct;
    }
    const nestedData: Object = obj['data'];
    if (nestedData !== undefined && nestedData !== null && typeof nestedData === 'object'
      && !Array.isArray(nestedData)) {
      const nested: string | null =
        contentOrNullSafe((nestedData as Record<string, Object>)['data']);
      if (nested !== null) {
        return nested;
      }
    }
    const resultValue: Object = obj['result'];
    if (resultValue !== undefined && resultValue !== null && typeof resultValue === 'object'
      && !Array.isArray(resultValue)) {
      const viaResult: string | null =
        contentOrNullSafe((resultValue as Record<string, Object>)['data']);
      if (viaResult !== null) {
        return viaResult;
      }
    }
    return '';
  }

  /** vendor 双层解包后 RC4 解密, 返回 shareData 原文; 失败抛 Error(中文文案与 vendor 同)。 */
  static decodeSharePayload(shareJsonRoot: Object, rc4Key: string): string {
    if (shareJsonRoot === null || typeof shareJsonRoot !== 'object'
      || Array.isArray(shareJsonRoot)) {
      throw new Error('WakeUP 课表响应未包含加密数据。');
    }
    const root: Record<string, Object> = shareJsonRoot as Record<string, Object>;
    const dataField: Object = root['data'];
    // vendor: data 为对象取其 data 字段, 否则 data 本身; 非字符串/空串 → 无加密数据
    let encrypted: string | null = null;
    if (dataField !== undefined && dataField !== null && typeof dataField === 'object'
      && !Array.isArray(dataField)) {
      encrypted = contentOrNullSafe((dataField as Record<string, Object>)['data']);
    }
    if (encrypted === null) {
      encrypted = contentOrNullSafe(dataField);
    }
    if (encrypted === null) {
      throw new Error('WakeUP 课表响应未包含加密数据。');
    }
    let decrypted: Object;
    try {
      decrypted = JSON.parse(
        WakeUpShareProtocol.rc4DecryptToString(encrypted, rc4Key)) as Object;
    } catch (e) {
      throw new Error('WakeUP 课表响应解密失败。');
    }
    // vendor typeof shareData !== "string" 判定 — 空串仍是字符串, 交由分段解析报段数不足
    if (decrypted === null || typeof decrypted !== 'object' || Array.isArray(decrypted)) {
      throw new Error('WakeUP 解密数据中未找到 shareData。');
    }
    const shareDataValue: Object = (decrypted as Record<string, Object>)['shareData'];
    if (typeof shareDataValue !== 'string') {
      throw new Error('WakeUP 解密数据中未找到 shareData。');
    }
    return shareDataValue as string;
  }

  /** vendor wakeupBytesToUtf8(wakeupRc4(wakeupBase64ToBytes(encrypted), rc4Key)): base64→bytes→rc4→utf8。 */
  static rc4DecryptToString(encryptedBase64: string, rc4Key: string): string {
    return WakeUpV6170Crypto.bytesToUtf8(
      WakeUpV6170Crypto.rc4Raw(
        WakeUpV6170Crypto.base64ToBytes(encryptedBase64), rc4Key));
  }

  // ---- shareData 五段解析与课程转换 (vendor parseRawScheduleData / convertToCourseJsonModel) ----

  static parseRawScheduleData(rawData: string): WakeUpShareParts {
    const parts: string[] = rawData.trim().split('\n');
    if (parts.length < 5) {
      throw new Error('数据格式不完整，预期至少包含 5 个部分。');
    }
    const baseParsed: Object = JSON.parse(parts[0]) as Object;
    const timeParsed: Object = JSON.parse(parts[1]) as Object;
    const uiParsed: Object = JSON.parse(parts[2]) as Object;
    const coursesParsed: Object = JSON.parse(parts[3]) as Object;
    const detailParsed: Object = JSON.parse(parts[4]) as Object;
    if (baseParsed === null || typeof baseParsed !== 'object' || Array.isArray(baseParsed)
      || uiParsed === null || typeof uiParsed !== 'object' || Array.isArray(uiParsed)) {
      throw new Error(getContext().resourceManager.getStringByNameSync('jwx_wakeup_segment_json_invalid'));
    }
    if (timeParsed === null || !Array.isArray(timeParsed)
      || coursesParsed === null || !Array.isArray(coursesParsed)
      || detailParsed === null || !Array.isArray(detailParsed)) {
      throw new Error(getContext().resourceManager.getStringByNameSync('jwx_wakeup_segment_json_invalid'));
    }
    const result: WakeUpShareParts = {
      baseConfig: baseParsed as Record<string, Object>,
      timeSlotsRaw: timeParsed as Object[],
      uiConfig: uiParsed as Record<string, Object>,
      coursesRaw: coursesParsed as Object[],
      courseDetailRaw: detailParsed as Object[],
    };
    return result;
  }

  /** vendor fetchAndParseData 的 uiConfig.nodes 归一(数组 / 正整数展开 / 否则空)。 */
  static normalizeNodes(uiConfig: Record<string, Object>): Set<number> {
    const raw: Object = uiConfig['nodes'];
    if (raw !== undefined && raw !== null && Array.isArray(raw)) {
      const out: Set<number> = new Set<number>();
      for (const item of raw as Object[]) {
        const node: number | null = primitiveIntOrNull(item);
        if (node !== null) {
          out.add(node);
        }
      }
      return out;
    }
    const asNumber: number | null = primitiveIntOrNull(raw);
    if (asNumber !== null && asNumber > 0) {
      const out: Set<number> = new Set<number>();
      for (let i = 1; i <= asNumber; i++) {
        out.add(i);
      }
      return out;
    }
    return new Set<number>();
  }

  /** vendor timeSlots 双过滤(00:00 端点 + node 白名单)。 */
  static convertTimeSlots(timeSlotsRaw: Object[], validNodes: Set<number>): SourcePeriodRow[] {
    const out: SourcePeriodRow[] = [];
    for (const el of timeSlotsRaw) {
      if (el === null || typeof el !== 'object' || Array.isArray(el)) {
        continue;
      }
      const slot: Record<string, Object> = el as Record<string, Object>;
      const startValue: string = slot['startTime'] === undefined
        ? '' : (jsonContent(slot['startTime']) ?? '');
      const endValue: string = slot['endTime'] === undefined
        ? '' : (jsonContent(slot['endTime']) ?? '');
      const node: number | null = primitiveIntOrNull(slot['node']);
      if (startValue === '00:00' || endValue === '00:00' || node === null
        || !validNodes.has(node)) {
        continue;
      }
      const row: SourcePeriodRow = { node: node, start: startValue, end: endValue };
      out.push(row);
    }
    return out;
  }

  /** vendor convertToSemesterStartDate: 斜杠转横线, 宽松解析 —
   *  按 Y-M-D 优先、M-D-Y 回退(锁定向量 '2025/9/1'→2025-09-01、'9/1/2025'→2025-09-01);
   *  越界(2025/13/45)与空串 → null(与 JS Invalid Date→null 一致)。 */
  static convertToSemesterStartDate(rawDate: string | null): string | null {
    if (rawDate === null) {
      return null;
    }
    const trimmed: string = rawDate.trim();
    if (trimmed.length === 0) {
      return null;
    }
    const text: string = trimmed.split('/').join('-');
    const re: RegExp = new RegExp('^(\\d{1,4})-(\\d{1,2})-(\\d{1,4})T?');
    const m: RegExpExecArray | null = re.exec(text);
    if (m === null) {
      return null;
    }
    const a: string = m[1];
    const b: string = m[2];
    const c: string = m[3];
    if (a.length === 4) {
      return WakeUpShareProtocol.isoLocalDate(Number(a), Number(b), Number(c));
    }
    return WakeUpShareProtocol.isoLocalDate(Number(c), Number(a), Number(b));
  }

  /** LocalDate.of + ISO_LOCAL_DATE 等价 (JS Date 对 0-99 年有 1900 基准偏移, 手工验日)。 */
  private static isoLocalDate(year: number, month: number, day: number): string | null {
    if (year < 1 || month < 1 || month > 12 || day < 1) {
      return null;
    }
    const daysInMonth: number[] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    let limit: number = daysInMonth[month - 1];
    if (month === 2 && (year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0))) {
      limit = 29;
    }
    if (day > limit) {
      return null;
    }
    return String(year).padStart(4, '0') + '-' + String(month).padStart(2, '0')
      + '-' + String(day).padStart(2, '0');
  }

  /** vendor convertToCourseJsonModel: coursesRaw id→courseName 映射 + detail 展开。
   *  id 以 JSON 字面量 content 作键 — 数字与字符串 id 的命中行为与 JS 对象键一致。 */
  static convertToCourseJsonModel(parts: WakeUpShareParts): Record<string, Object>[] {
    const courseMap: Map<string, string> = new Map<string, string>();
    for (const el of parts.coursesRaw) {
      if (el === null || typeof el !== 'object' || Array.isArray(el)) {
        continue;
      }
      const course: Record<string, Object> = el as Record<string, Object>;
      const id: string | null = contentOrNullSafe(course['id']);
      if (id === null) {
        continue;
      }
      const nameValue: string | null = contentOrNullSafe(course['courseName']);
      courseMap.set(id, nameValue === null ? '' : nameValue);
    }
    const out: Record<string, Object>[] = [];
    for (const el of parts.courseDetailRaw) {
      if (el === null || typeof el !== 'object' || Array.isArray(el)) {
        continue;
      }
      const detail: Record<string, Object> = el as Record<string, Object>;
      const id: string | null = contentOrNullSafe(detail['id']);
      if (id === null || !courseMap.has(id)) {
        continue;
      }
      const day: number | null = primitiveIntOrNull(detail['day']);
      const startNode: number | null = primitiveIntOrNull(detail['startNode']);
      const step: number | null = primitiveIntOrNull(detail['step']);
      const startWeek: number | null = primitiveIntOrNull(detail['startWeek']);
      const endWeek: number | null = primitiveIntOrNull(detail['endWeek']);
      const type: number | null = primitiveIntOrNull(detail['type']);
      if (day === null || startNode === null || step === null || startWeek === null
        || endWeek === null || type === null) {
        continue;
      }
      const courseInfo: string = courseMap.get(id) as string;
      const weeks: number[] = [];
      for (let i = startWeek; i <= endWeek; i++) {
        if (type === 0 || (type === 1 && i % 2 !== 0) || (type === 2 && i % 2 === 0)) {
          weeks.push(i);
        }
      }
      const teacherValue: string | null = contentOrNullSafe(detail['teacher']);
      const roomValue: string | null = contentOrNullSafe(detail['room']);
      const model: Record<string, Object> = {};
      model['name'] = courseInfo;
      model['teacher'] = teacherValue === null ? '' : teacherValue;
      model['position'] = roomValue === null ? '' : roomValue;
      model['day'] = day;
      model['startSection'] = startNode;
      model['endSection'] = startNode + step - 1;
      const weekValues: Object[] = [];
      for (const week of weeks) {
        weekValues.push(week);
      }
      model['weeks'] = weekValues;
      out.push(model);
    }
    return out;
  }
}

/** Android Pair<String,String> makeSignA 返回形态。 */
export interface WakeUpSignAPair {
  signA: string;
  rand10: string;
}

/** Android data class ShareRequest。 */
export interface WakeUpShareRequest {
  rc4Key: string;
  body: string;
}

/** Android data class ShareParts。 */
export interface WakeUpShareParts {
  baseConfig: Record<string, Object>;
  timeSlotsRaw: Object[];
  uiConfig: Record<string, Object>;
  coursesRaw: Object[];
  courseDetailRaw: Object[];
}

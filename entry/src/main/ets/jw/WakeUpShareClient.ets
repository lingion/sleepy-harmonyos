import { http } from '@kit.NetworkKit';
import { WakeUpKvPair } from './WakeUpV6170Crypto';
import { WakeUpShareProtocol, WakeUpDevice, WakeUpProtocolConstants, WakeUpShareParts,
  WakeUpSignAPair, WakeUpShareRequest, WAKEUP_V6170, WAKEUP_KEY_PATTERN, wakeUpCreateDevice,
  contentOrNullSafe, primitiveIntOrNull } from './WakeUpShareProtocol';
import { SourcePeriodRow } from './JwExplicitScheduleBounds';

/**
 * 对应 Android data/jw/WakeUpShareClient.kt (internal object → export class)。
 * WakeUp 课程表分享口令在线客户端 — 拾光 GLOBAL_TOOLS/wake_up.js v6.1.70
 * wakeupDecodeShareCode / fetchAndParseData 的移植实现。
 *
 * 出处: shiguang_warehouse `schools/resources/GLOBAL_TOOLS/wake_up.js`（致谢见许可页）。
 * 协议细节(两段 POST、头部、超时 15s、错误文案)与 vendor 逐条对齐;
 * 纯函数层在 WakeUpShareProtocol / WakeUpV6170Crypto, 金标向量锁定。
 * 口令、签名与 token 不落日志。
 *
 * 用户入口: 「课表管理 → 添加课表 → 粘贴课表文本」粘贴口令或含「分享口令」的
 * 分享文案(AddTableScreen.buildImportPreview 的 looksLikeShareCode 窄窗判别);
 * 外部分享文本透传同一通路。
 */
export class WakeUpShareClient {
  private static readonly CONNECT_TIMEOUT_MS: number = 15000;
  private static readonly READ_TIMEOUT_MS: number = 15000;

  private constructor() {
  }

  /**
   * 判断粘贴文本是否为 WakeUP 分享口令形态(在线拉取通路唯一入口)。
   * 窄窗设计 — 既有离线格式(JSON 以 { 开头、ICS、HTML)不可能命中:
   *  1. 全文去空白后恰为裸口令(^[A-Za-z0-9_-]{8,200}$);
   *  2. 或含「分享口令」关键词且 validateKey 通过(extractKeyFromText 命中 labelled 分支)。
   */
  static looksLikeShareCode(text: string): boolean {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      return false;
    }
    // Android: WakeUpShareProtocol.KEY_PATTERN.matches(trimmed) — matchEntire → ^...$ 锚定。
    if (WAKEUP_KEY_PATTERN.test(trimmed)) {
      return true;
    }
    return trimmed.includes('分享口令') && WakeUpShareProtocol.validateKey(trimmed) === null;
  }

  /**
   * 主入口: 分享文本/口令 → 两段官方请求 → shareData 五段 → Sleepy 可解析的 WakeUp JSON。
   * 返回值直接喂 ScheduleParser.parse(parseWakeUpJson 分支)。
   */
  static async fetchScheduleJson(input: string,
    device: WakeUpDevice = wakeUpCreateDevice(),
    constants: WakeUpProtocolConstants = WAKEUP_V6170): Promise<string> {
    const code: string = WakeUpShareProtocol.extractKeyFromText(input);
    const invalid: string | null = WakeUpShareProtocol.validateKey(code);
    if (invalid !== null) {
      throw new Error(invalid);
    }
    const shareData: string =
      await WakeUpShareClient.fetchRawShareData(code, device, constants);
    return WakeUpShareClient.buildScheduleJson(
      WakeUpShareProtocol.parseRawScheduleData(shareData));
  }

  /** vendor wakeupDecodeShareCode: antispam → signB → token → share → RC4 解密 → shareData 原文。 */
  static async fetchRawShareData(code: string, device: WakeUpDevice,
    constants: WakeUpProtocolConstants): Promise<string> {
    const commonParams: WakeUpKvPair[] =
      WakeUpShareProtocol.makeCommonParams(device, constants);
    const signPair: WakeUpSignAPair = WakeUpShareProtocol.makeSignA(device.cuid);
    const antispamText: string = await WakeUpShareClient.postForm(
      constants.host + constants.antispamPath,
      WakeUpShareProtocol.antispamBody(signPair.signA, commonParams),
      device);
    let antispamJson: Object;
    try {
      antispamJson = JSON.parse(antispamText) as Object;
    } catch (e) {
      throw new Error('WakeUP antispam 响应格式无效。');
    }
    const signB: string = WakeUpShareProtocol.extractSignB(antispamJson);
    if (signB.length === 0) {
      throw new Error('WakeUP antispam 响应未包含签名数据。');
    }

    const token: string = WakeUpShareProtocol.tokenFromSignB(signB, signPair.rand10);
    const shareRequest: WakeUpShareRequest =
      WakeUpShareProtocol.buildShareRequest(code, token, device, commonParams,
        Date.now(), constants);
    const shareText: string = await WakeUpShareClient.postForm(
      constants.host + constants.sharePath, shareRequest.body, device);
    let shareJson: Object;
    try {
      shareJson = JSON.parse(shareText) as Object;
    } catch (e) {
      throw new Error('WakeUP 课表响应格式无效。');
    }
    return WakeUpShareProtocol.decodeSharePayload(shareJson, shareRequest.rc4Key);
  }

  /** vendor wakeupPostForm: 头部与 15s 超时逐条对齐; 非 2xx 抛 vendor 中文文案。 */
  private static async postForm(url: string, body: string, device: WakeUpDevice): Promise<string> {
    const client: http.HttpRequest = http.createHttp();
    try {
      const header: Record<string, string> = {};
      header['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
      header['na__zyb_source__'] = 'wakeup';
      header['zyb-cuid'] = device.cuid;
      header['zyb-adid'] = device.adid;
      if (device.did.length > 0) {
        header['zyb-did'] = device.did;
      }
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        connectTimeout: WakeUpShareClient.CONNECT_TIMEOUT_MS,
        readTimeout: WakeUpShareClient.READ_TIMEOUT_MS,
        header: header,
        extraData: body,
      };
      const response: http.HttpResponse = await client.request(url, options);
      const code: number = response.responseCode;
      if (code < 200 || code > 299) {
        throw new Error('WakeUP 服务请求失败（HTTP ' + code + '）。');
      }
      return response.result as string;
    } finally {
      client.destroy();
    }
  }

  // ---- shareData → Sleepy 可解析的 WakeUp JSON (vendor fetchAndParseData 输出形态) ----

  /**
   * 五段 ShareParts → {"name","startDate","courses":[...],"tableInfo":{"timeList","nodesPerDay"}}。
   * 字段名按 ScheduleParser.parseWakeUpJson 消费面: courses 用 startNode/step/startWeek/endWeek/type
   * (vendor CourseJsonModel 的 startSection/endSection/weeks 与之一一对应, 无信息损失);
   * tableInfo.timeList 用 vendor saveTimeSlots 的 {node,startTime,endTime} 形态。
   * startDate 为 null 时省略字段 — parseWakeUpJson 自带当日兜底, 不伪造 1970
   * (与 JS 端 epoch 行为的记录偏差: Sleepy 语义里 null 学期起点应回落到今天而非纪元)。
   */
  static buildScheduleJson(parts: WakeUpShareParts): string {
    const validNodes: Set<number> = WakeUpShareProtocol.normalizeNodes(parts.uiConfig);
    const timeList: SourcePeriodRow[] =
      WakeUpShareProtocol.convertTimeSlots(parts.timeSlotsRaw, validNodes);
    const courses: Record<string, Object>[] = [];
    for (const el of parts.courseDetailRaw) {
      if (el === null || typeof el !== 'object' || Array.isArray(el)) {
        continue;
      }
      const detail: Record<string, Object> = el as Record<string, Object>;
      const id: string | null = WakeUpShareClient.primitiveContent(detail['id']);
      if (id === null) {
        continue;
      }
      const courseName: string | null =
        WakeUpShareClient.findCourseName(parts.coursesRaw, id);
      if (courseName === null) {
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
      const teacherValue: string | null = contentOrNullSafe(detail['teacher']);
      const roomValue: string | null = contentOrNullSafe(detail['room']);
      const noteValue: string | null = contentOrNullSafe(detail['courseNote']);
      const course: Record<string, Object> = {};
      course['name'] = courseName;
      course['teacher'] = teacherValue === null ? '' : teacherValue;
      course['position'] = roomValue === null ? '' : roomValue;
      course['note'] = noteValue === null ? '' : noteValue;
      course['day'] = day;
      course['startNode'] = startNode;
      course['step'] = step;
      course['startWeek'] = startWeek;
      course['endWeek'] = endWeek;
      course['type'] = type;
      const ownTime: string | null = WakeUpShareClient.primitiveContent(detail['ownTime']);
      if (ownTime === 'true') {
        const startClock: string | null = contentOrNullSafe(detail['startTime']);
        const endClock: string | null = contentOrNullSafe(detail['endTime']);
        course['startTime'] = startClock === null ? '' : startClock;
        course['endTime'] = endClock === null ? '' : endClock;
      }
      courses.push(course);
    }
    const startDateValue: string | null = contentOrNullSafe(parts.uiConfig['startDate']);
    const startDate: string | null =
      WakeUpShareProtocol.convertToSemesterStartDate(startDateValue);
    const maxWeek: number | null = primitiveIntOrNull(parts.uiConfig['maxWeek']);
    const root: Record<string, Object> = {};
    const tableName: string | null = contentOrNullSafe(parts.uiConfig['tableName']);
    root['name'] = tableName === null ? 'WakeUP 分享课表' : tableName;
    if (startDate !== null) {
      root['startDate'] = startDate;
    }
    const courseValues: Object[] = [];
    for (const course of courses) {
      courseValues.push(course);
    }
    root['courses'] = courseValues;
    const tableInfo: Record<string, Object> = {};
    const timeValues: Object[] = [];
    for (const slot of timeList) {
      const entry: Record<string, Object> = {};
      entry['node'] = slot.node;
      entry['startTime'] = slot.start;
      entry['endTime'] = slot.end;
      timeValues.push(entry);
    }
    tableInfo['timeList'] = timeValues;
    let maxNode: number | null = null;
    for (const node of validNodes) {
      if (maxNode === null || node > maxNode) {
        maxNode = node;
      }
    }
    if (maxNode !== null) {
      tableInfo['nodesPerDay'] = maxNode;
    }
    if (maxWeek !== null) {
      tableInfo['maxWeek'] = maxWeek;
    }
    root['tableInfo'] = tableInfo;
    return JSON.stringify(root);
  }

  /** kotlinx JsonPrimitive.content 等价 (null/复杂类型 → null)。 */
  private static primitiveContent(value: Object | undefined | null): string | null {
    if (value === undefined || value === null) {
      return null;
    }
    if (typeof value === 'string') {
      return value as string;
    }
    if (typeof value === 'number' || typeof value === 'boolean') {
      return String(value);
    }
    return null;
  }

  /** coursesRaw 首个 id content 命中项的 courseName(非空才返回), 未命中/空名 → null。 */
  private static findCourseName(coursesRaw: Object[], id: string): string | null {
    for (const el of coursesRaw) {
      if (el === null || typeof el !== 'object' || Array.isArray(el)) {
        continue;
      }
      const course: Record<string, Object> = el as Record<string, Object>;
      const courseId: string | null = WakeUpShareClient.primitiveContent(course['id']);
      if (courseId === id) {
        return contentOrNullSafe(course['courseName']);
      }
    }
    return null;
  }
}

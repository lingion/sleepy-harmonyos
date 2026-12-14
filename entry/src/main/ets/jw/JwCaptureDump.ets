/**
 * JwCaptureDump — 排查全量包 dump, 1:1 移植 Android
 * ui/screen/imports/JwCaptureDump.kt (683L) + DiagDumpProgress.kt + JwDiagnosticSnapshot.kt。
 *
 * zip 布局/文件名/说明文案与 Android 逐字一致 (INDEX.txt / summary.txt / frames/ /
 * dom-inventory.txt / netlog.txt / console.txt / cookies-full.txt / 5-storage /
 * 2-inline / 4-net-replay / 4-net-live / 6-logs / env/device.txt)。
 * 凭据脱敏边界与 Android 相同: REDACTED_KEYS 23 键 + URL query 凭据 + form 对。
 *
 * 平台差异 (如实记录):
 *   - Android MediaStore Downloads 自动落盘 Download/Sleepy/教务日志/;
 *     鸿蒙无静默写公共 Downloads 的权限口径, 对位 BackupPage.exportLocal 既有模式:
 *     picker.DocumentViewPicker.save 用户选位置 + fileIo 写入 + systemShare 拉分享面板。
 *   - env/device.txt 的 Android Build/WebView 版本字段对位 deviceInfo.osFullName/
 *     sdkApiVersion/productModel; ArkWeb 无公开内核版本 API, webviewVersion 记 (none)。
 *   - 4-downloads/ 下载实体: Android DownloadManager 截前 2MB; ArkWeb onDownloadStart
 *     只给元数据, 实体字节不可得, 只落 manifest 元数据 (已在 collector 注释记录)。
 */
import { JwSchoolInfo } from './JwSchoolInfo';
import { FrameCaptureResult, FrameCaptureStatus } from './JwWebViewFrameCapture';
import { ZipEntry, utf8Encode, zipStore } from '../utils/MigrationZip';
import { getVersionName, getVersionCode } from '../utils/VersionUtils';
import { deviceInfo } from '@kit.BasicServicesKit';

// ── DiagDumpProgress.kt ──

/** 枚举顺序 = exportDiagnosticDump 管线真实采集顺序 (枚举序即 UI 展示序)。 */
export enum DumpStage {
  DomInventory = 0,
  Storage = 1,
  Links = 2,
  NetworkSnapshot = 3,
  NetworkReplay = 4,
  ResourceReplay = 5,
  Cookies = 6,
  ZipAssembly = 7,
  SaveShare = 8,
}

/** DumpStage.labelRes 对位 — string.json 键名。 */
export function dumpStageLabelKey(stage: DumpStage): string {
  switch (stage) {
    case DumpStage.DomInventory: return 'jw_diag_stage_dom_inventory';
    case DumpStage.Storage: return 'jw_diag_stage_storage';
    case DumpStage.Links: return 'jw_diag_stage_links';
    case DumpStage.NetworkSnapshot: return 'jw_diag_stage_network_snapshot';
    case DumpStage.NetworkReplay: return 'jw_diag_stage_network_replay';
    case DumpStage.ResourceReplay: return 'jw_diag_stage_resource_replay';
    case DumpStage.Cookies: return 'jw_diag_stage_cookies';
    case DumpStage.ZipAssembly: return 'jw_diag_stage_zip';
    default: return 'jw_diag_stage_save_share';
  }
}

export const DUMP_STAGE_COUNT: number = 9;

/** 单一进度快照 — percent = 已完成步骤数/总步骤数, 钳位 0..100。 */
export class DiagDumpProgress {
  stage: DumpStage;
  stepsDone: number;

  constructor(stage: DumpStage, stepsDone: number) {
    this.stage = stage;
    this.stepsDone = stepsDone;
  }

  get totalCount(): number {
    return DUMP_STAGE_COUNT;
  }

  get percent(): number {
    const raw: number = Math.floor(this.stepsDone * 100 / DUMP_STAGE_COUNT);
    return Math.max(0, Math.min(100, raw));
  }
}

// ── JwDiagnosticSnapshot.kt ──

export class JwDiagnosticSnapshot {
  result: FrameCaptureResult;
  domInventoryJson: string | null;
  cookiesFull: string | null;
  storageJson: string | null;
  linksJson: string | null;
  resourceReplayJson: string | null;
  networkLiveJson: string | null;

  constructor(result: FrameCaptureResult, domInventoryJson: string | null = null,
    cookiesFull: string | null = null, storageJson: string | null = null,
    linksJson: string | null = null, resourceReplayJson: string | null = null,
    networkLiveJson: string | null = null) {
    this.result = result;
    this.domInventoryJson = domInventoryJson;
    this.cookiesFull = cookiesFull;
    this.storageJson = storageJson;
    this.linksJson = linksJson;
    this.resourceReplayJson = resourceReplayJson;
    this.networkLiveJson = networkLiveJson;
  }
}

// ── 会话证据文本 (JwDiagnosticSession 的导出面, 由 collector 供数) ──

export interface JwDumpSessionTexts {
  sessionId: string;
  netlog: string;
  consoleText: string;
  /** exportJsNetwork 默认值 — 无 live 快照时的兜底 JSON 数组文本 */
  jsNetworkJson: string;
  /** exportDownloads 文本; 无下载记录时只有 "# Download metadata" 头两行 */
  downloadsText: string;
}

// ── 脱敏 (kt redact* 族逐条) ──

const REDACTED_KEYS: string[] = [
  'authorization', 'cookie', 'setcookie', 'token', 'ytoken', 'jwt', 'sid',
  'session', 'sessionid', 'jessionid', 'password', 'passwd', 'secret', 'ticket',
  'csrf', 'xsrf', 'credential', 'apikey', 'accesskey', 'refreshkey',
  'viewstate', 'eventvalidation',
];
const REDACTED_VALUE: string = '<redacted>';

function normalizedKey(key: string): string {
  return key.toLowerCase().replace(/[^a-z0-9]/g, '');
}

function isRedactedKey(key: string): boolean {
  return REDACTED_KEYS.indexOf(normalizedKey(key)) >= 0;
}

export function redactCookies(raw: string): string {
  if (raw.trim().length === 0 || raw === '(no cookies captured)') {
    return raw;
  }
  const parts: string[] = [];
  for (const part of raw.split(';')) {
    const eq: number = part.indexOf('=');
    const name: string = (eq >= 0 ? part.substring(0, eq) : part).trim();
    if (name.length > 0) {
      parts.push(name + '=' + REDACTED_VALUE);
    }
  }
  return parts.join('; ');
}

function redactUrl(url: string): string {
  if (url.trim().length === 0) {
    return url;
  }
  return url.replace(/([?&](?:token|ticket|sid|session|authorization|password|secret|code)=)[^&#]*/gi,
    '$1' + REDACTED_VALUE);
}

function redactEmbeddedText(value: string): string {
  const trimmed: string = value.trim();
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    return redactJsonSecrets(value);
  }
  if (trimmed.indexOf('=') < 0) {
    return value;
  }
  const pairs: string[] = value.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const pair: string = pairs[i];
    const eq: number = pair.indexOf('=');
    const key: string = (eq >= 0 ? pair.substring(0, eq) : pair).trim();
    if (isRedactedKey(key)) {
      pairs[i] = pair.substring(0, eq >= 0 ? eq : pair.length) + '=' + REDACTED_VALUE;
    }
  }
  return pairs.join('&');
}

function redactJsonValue(key: string | null, value: Object | null | undefined): Object | null {
  if (value === null || value === undefined) {
    return null;
  }
  const nk: string = key === null ? '' : normalizedKey(key);
  if (key !== null && isRedactedKey(key)) {
    return REDACTED_VALUE;
  }
  if (nk === 'url' || nk === 'finalurl') {
    return redactUrl(String(value));
  }
  if (nk === 'requestbody' || nk === 'responsebody') {
    return redactEmbeddedText(String(value));
  }
  if (Array.isArray(value)) {
    const arr: Object[] = value as Object[];
    const out: Object[] = [];
    for (let i = 0; i < arr.length; i++) {
      out.push(redactJsonValue(null, arr[i]) as Object);
    }
    return out;
  }
  if (typeof value === 'object') {
    const src: Record<string, Object> = value as Record<string, Object>;
    const out: Record<string, Object> = {};
    const keys: string[] = Object.keys(src);
    for (let i = 0; i < keys.length; i++) {
      out[keys[i]] = redactJsonValue(keys[i], src[keys[i]]) as Object;
    }
    return out;
  }
  return value;
}

export function redactJsonSecrets(json: string): string {
  const trimmed: string = json.trim();
  if (trimmed.length === 0) {
    return json;
  }
  try {
    const parsed: Object = JSON.parse(trimmed) as Object;
    return JSON.stringify(redactJsonValue(null, parsed));
  } catch (e) {
    return redactEmbeddedText(json);
  }
}

// ── FrameCaptureStatus 名 (kt enum.toString()) ──

export function frameStatusName(status: FrameCaptureStatus): string {
  switch (status) {
    case FrameCaptureStatus.OK: return 'OK';
    case FrameCaptureStatus.EMPTY_SEMESTER: return 'EMPTY_SEMESTER';
    case FrameCaptureStatus.WRONG_PAGE: return 'WRONG_PAGE';
    case FrameCaptureStatus.CROSS_DOMAIN_IFRAME_BLOCKED: return 'CROSS_DOMAIN_IFRAME_BLOCKED';
    case FrameCaptureStatus.CONTAINER_EMPTY_AFTER_DELAY: return 'CONTAINER_EMPTY_AFTER_DELAY';
    case FrameCaptureStatus.SESSION_EXPIRED: return 'SESSION_EXPIRED';
    case FrameCaptureStatus.IFRAME_NAV_PENDING: return 'IFRAME_NAV_PENDING';
    default: return 'UNKNOWN';
  }
}

// ── zip 组装 ──

const ZIP_BASE: string = 'sleepy-jw-dump';

interface ManifestRow {
  path: string;
  desc: string;
}

function safeFrameName(framePath: string): string {
  return framePath.replace(/[^A-Za-z0-9_-]/g, '_').substring(0, 80);
}

function asArray(raw: string | null): Object[] {
  if (raw === null || raw.trim().length === 0) {
    return [];
  }
  try {
    const parsed: Object = JSON.parse(raw) as Object;
    return Array.isArray(parsed) ? parsed as Object[] : [];
  } catch (e) {
    return [];
  }
}

function optString(row: Record<string, Object>, key: string, fallback: string = ''): string {
  const v: Object | undefined = row[key];
  return typeof v === 'string' ? v as string : fallback;
}

function optInt(row: Record<string, Object>, key: string, fallback: number): number {
  const v: Object | undefined = row[key];
  return typeof v === 'number' ? v as number : fallback;
}

function optObject(row: Record<string, Object>, key: string): Record<string, Object> | null {
  const v: Object | undefined = row[key];
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function utf8Size(s: string): number {
  return utf8Encode(s).length;
}

/**
 * parseNetworkLiveRoot (kt:255-283): 三种到达形态归一成 {live,replay,weeks}。
 * 1. 双引号包裹的 eval 原样回传 → 解外层字符串字面量;
 * 2. 裸数组 → {live:[...]};
 * 3. 正常对象。解析失败 = 空对象兜底, 绝不静默丢已捕获证据。
 */
export function parseNetworkLiveRoot(json: string | null): Record<string, Object> {
  let raw: string = json === null ? '' : json.trim();
  if (raw.length === 0) {
    return {};
  }
  if (raw.startsWith('"')) {
    try {
      const unwrapped: Object = JSON.parse(raw) as Object;
      if (typeof unwrapped === 'string') {
        raw = unwrapped as string;
      }
    } catch (e) { /* 保留原文 */ }
  }
  if (raw.startsWith('[')) {
    try {
      const arr: Object = JSON.parse(raw) as Object;
      if (Array.isArray(arr)) {
        const out: Record<string, Object> = {};
        out['live'] = arr;
        return out;
      }
    } catch (e) { /* 落空对象 */ }
    return {};
  }
  try {
    const obj: Object = JSON.parse(raw) as Object;
    if (typeof obj === 'object' && !Array.isArray(obj)) {
      return obj as Record<string, Object>;
    }
  } catch (e) { /* 落空对象 */ }
  return {};
}

function harHeaders(map: Record<string, Object> | null): Object[] {
  const out: Object[] = [];
  if (map === null) {
    return out;
  }
  const keys: string[] = Object.keys(map);
  for (let i = 0; i < keys.length; i++) {
    const item: Record<string, Object> = {};
    item['name'] = keys[i];
    item['value'] = optString(map, keys[i]);
    out.push(item);
  }
  return out;
}

function harQueryString(url: string): Object[] {
  const out: Object[] = [];
  const q: number = url.indexOf('?');
  if (q < 0) {
    return out;
  }
  let query: string = url.substring(q + 1);
  const hash: number = query.indexOf('#');
  if (hash >= 0) {
    query = query.substring(0, hash);
  }
  if (query.trim().length === 0) {
    return out;
  }
  for (const item of query.split('&')) {
    const eq: number = item.indexOf('=');
    const pair: Record<string, Object> = {};
    pair['name'] = eq >= 0 ? item.substring(0, eq) : item;
    pair['value'] = eq >= 0 ? item.substring(eq + 1) : '';
    out.push(pair);
  }
  return out;
}

/** HAR 1.2 (kt buildHar) — body 截 64KiB, content.size 记全量字节。 */
function buildHar(rows: Object[]): string | null {
  if (rows.length === 0) {
    return null;
  }
  const entries: Object[] = [];
  for (let i = 0; i < rows.length; i++) {
    if (typeof rows[i] !== 'object' || rows[i] === null || Array.isArray(rows[i])) {
      continue;
    }
    const row: Record<string, Object> = rows[i] as Record<string, Object>;
    const method: string = optString(row, 'method', 'GET');
    const url: string = optString(row, 'url');
    const requestHeaders: Record<string, Object> | null = optObject(row, 'requestHeaders');
    const requestBody: string = optString(row, 'requestBody');
    const request: Record<string, Object> = {};
    request['method'] = method;
    request['url'] = url;
    request['httpVersion'] = 'HTTP/1.1';
    request['cookies'] = [];
    request['headers'] = harHeaders(requestHeaders);
    request['queryString'] = harQueryString(url);
    request['headersSize'] = -1;
    request['bodySize'] = utf8Size(requestBody);
    if (requestBody.length > 0) {
      const postData: Record<string, Object> = {};
      postData['mimeType'] = requestHeaders === null ? '' : optString(requestHeaders, 'Content-Type');
      postData['text'] = requestBody;
      request['postData'] = postData;
    }
    const status: number = optInt(row, 'status', -1);
    const responseHeaders: Record<string, Object> | null = optObject(row, 'responseHeaders');
    const rawBody: string = optString(row, 'responseBody');
    const truncated: string = rawBody.length > 65536 ? rawBody.substring(0, 65536) : rawBody;
    const content: Record<string, Object> = {};
    content['size'] = utf8Size(rawBody);
    content['text'] = truncated;
    content['mimeType'] = responseHeaders === null ? 'application/octet-stream'
      : optString(responseHeaders, 'Content-Type', 'application/octet-stream');
    const response: Record<string, Object> = {};
    response['status'] = status < 0 ? 0 : status;
    response['statusText'] = status < 0 ? 'unknown' : '';
    response['httpVersion'] = 'HTTP/1.1';
    response['cookies'] = [];
    response['headers'] = harHeaders(responseHeaders);
    response['content'] = content;
    response['redirectURL'] = (status >= 300 && status <= 399) ? optString(row, 'finalUrl') : '';
    response['headersSize'] = -1;
    response['bodySize'] = utf8Size(rawBody);
    const timings: Record<string, Object> = {};
    timings['send'] = 0;
    timings['wait'] = 0;
    timings['receive'] = 0;
    const entry: Record<string, Object> = {};
    entry['startedDateTime'] = '1970-01-01T00:00:00.000Z';
    entry['time'] = 0;
    entry['request'] = request;
    entry['response'] = response;
    const cache: Record<string, Object> = {};
    entry['cache'] = cache;
    entry['timings'] = timings;
    entries.push(entry);
  }
  const creator: Record<string, Object> = {};
  creator['name'] = 'sleepy-android';
  creator['version'] = 'android';
  const log: Record<string, Object> = {};
  log['version'] = '1.2';
  log['creator'] = creator;
  log['entries'] = entries;
  const root: Record<string, Object> = {};
  root['log'] = log;
  return JSON.stringify(root);
}

export class JwCaptureDump {
  private constructor() {
  }

  /** zip 文件名 — sleepy-jw-dump-{sessionId}.zip (kt ZIP_BASE + currentSessionId) */
  static zipName(sessionId: string): string {
    return ZIP_BASE + '-' + sessionId + '.zip';
  }

  /**
   * 纯函数 — 全部证据打成 zip 字节 (STORE)。不触碰系统 API, 契约测试直接跑。
   * 参数与 kt buildZip 九参重载一一对位。
   */
  static buildZip(school: JwSchoolInfo, result: FrameCaptureResult,
    session: JwDumpSessionTexts,
    domInventoryJson: string | null, cookiesFull: string | null,
    storageJson: string | null, linksJson: string | null,
    resourceReplayJson: string | null, networkLiveJson: string | null): Uint8Array {
    const entries: ZipEntry[] = [];
    const manifest: ManifestRow[] = [];
    const writeText = (name: string, content: string, description: string): void => {
      entries.push(new ZipEntry(name, utf8Encode(content)));
      manifest.push({ path: name, desc: description });
    };

    // summary.txt (kt writeSummary)
    const sb: string[] = [];
    sb.push('# Sleepy JW Diagnostic Summary');
    sb.push('session=' + session.sessionId);
    sb.push('appVersion=' + getVersionName() + ' (' + String(getVersionCode()) + ')');
    sb.push('debug=false');
    sb.push('school=' + school.name + ' type=' + (school.type ?? '') + ' url=' + school.url);
    sb.push('status=' + frameStatusName(result.status));
    sb.push('courseCount=' + String(result.courseCount));
    sb.push('selectedFramePath=' + (result.selectedFramePath === null ? '<none>' : result.selectedFramePath.join('/')));
    sb.push('matchedAnchors=' + result.matchedAnchors.join(','));
    sb.push('retryCount=' + String(result.retryCount) + ' maxDepthReached=' + String(result.maxDepthReached));
    sb.push('blockedFrames=' + result.blockedFrames.join(';'));
    sb.push('skippedFrames=' + result.skippedFrames.join(','));
    sb.push('diagnosticHint=' + result.diagnosticHint);
    writeText('summary.txt', sb.join('\n') + '\n', '状态/锚点/帧路径/重试/hint/学校/版本');

    // frames/ (kt writeFrames): 全帧落盘, 选中帧 0- 前缀
    const seen: Set<string> = new Set<string>();
    let idx: number = 1;
    const selectedJoined: string = result.selectedFramePath === null ? ''
      : safeFrameName(result.selectedFramePath.join('_'));
    for (const pair of result.allFrames) {
      if (pair.length < 2) {
        continue;
      }
      const framePath: string = pair[0];
      const html: string = pair[1];
      if (html.trim().length === 0) {
        continue;
      }
      const safe: string = safeFrameName(framePath);
      if (seen.has(safe)) {
        continue;
      }
      seen.add(safe);
      const isSel: boolean = result.selectedFramePath !== null && safeFrameName(framePath).endsWith(selectedJoined);
      const path: string = isSel ? 'frames/0-' + safe + '.html' : 'frames/' + String(idx) + '-' + safe + '.html';
      writeText(path, html, isSel ? '选中 frame 的 outerHTML 原文' : '可达 frame outerHTML 原文');
      idx++;
    }
    let hasFrame: boolean = false;
    for (const row of manifest) {
      if (row.path.startsWith('frames/')) {
        hasFrame = true;
        break;
      }
    }
    if (!hasFrame && result.html.trim().length > 0) {
      const last: string = result.selectedFramePath !== null && result.selectedFramePath.length > 0
        ? result.selectedFramePath[result.selectedFramePath.length - 1] : 'selected';
      writeText('frames/0-' + safeFrameName(last) + '.html', result.html,
        '选中 frame 的 outerHTML 原文(无全帧快照兜底)');
    }

    // dom-inventory.txt (kt writeInventory)
    const inventory: string = domInventoryJson !== null && domInventoryJson.trim().length > 0
      ? domInventoryJson : '{"url":"(no document)","total":0,"items":[]}';
    writeText('dom-inventory.txt', inventory, 'DOM 可点元素清单(a/button/input/select/textarea/label)');

    writeText('netlog.txt', session.netlog, '全程网络请求(方法/状态/MIME/请求头/响应头/重定向)');
    writeText('console.txt', session.consoleText, 'WebView console 输出');
    writeText('cookies-full.txt',
      redactCookies(cookiesFull === null || cookiesFull.length === 0 ? '(no cookies captured)' : cookiesFull),
      'Cookie 名称清单(值已脱敏, 排查登录态)');
    writeText('5-storage/storage.json',
      redactJsonSecrets(storageJson === null || storageJson.length === 0
        ? '{"sessionStorage":{},"localStorage":{}}' : storageJson),
      'Web Storage 键值(凭据值已脱敏)');
    writeText('2-inline/links.json',
      linksJson === null || linksJson.length === 0 ? '{"links":[],"selects":[]}' : linksJson,
      '页面链接全集 + select 下拉枚举(学期码)');

    // 4-net-replay (kt writeResourceReplay): 有 error 的条目只留元数据
    if (resourceReplayJson !== null && resourceReplayJson.trim().length > 0) {
      const rows: Object[] = asArray(resourceReplayJson);
      if (rows.length > 0 || resourceReplayJson.trim().startsWith('[')) {
        writeText('4-net-replay/manifest.json', JSON.stringify(rows), '资源重取结果与失败原因');
        for (let i = 0; i < rows.length; i++) {
          if (typeof rows[i] !== 'object' || rows[i] === null || Array.isArray(rows[i])) {
            continue;
          }
          const row: Record<string, Object> = rows[i] as Record<string, Object>;
          const body: string = optString(row, 'body');
          if (body.trim().length === 0 || row['error'] !== undefined) {
            continue;
          }
          writeText('4-net-replay/' + String(i + 1) + '.body', body, '同源资源真实响应体');
        }
      }
    }

    // 4-net-live / 6-logs (kt writeNetworkLive)
    const liveRoot: Record<string, Object> = parseNetworkLiveRoot(
      networkLiveJson === null || networkLiveJson.trim().length === 0 ? session.jsNetworkJson : networkLiveJson);
    const liveRaw: Object | undefined = liveRoot['live'];
    const liveRows: Object[] = Array.isArray(liveRaw) ? liveRaw as Object[] : [];
    let redactedRows: Object[] = [];
    try {
      const redacted: Object = JSON.parse(redactJsonSecrets(JSON.stringify(liveRows))) as Object;
      redactedRows = Array.isArray(redacted) ? redacted as Object[] : [];
    } catch (e) {
      redactedRows = [];
    }
    const replayRaw: Object | undefined = liveRoot['replay'];
    const replay: Object[] = Array.isArray(replayRaw) ? replayRaw as Object[] : [];
    const weeksRaw: Object | undefined = liveRoot['weeks'];
    const weeks: Object[] = Array.isArray(weeksRaw) ? weeksRaw as Object[] : [];
    writeText('4-net-live/manifest.json', JSON.stringify(redactedRows), '页面运行时真实 fetch/XHR 请求与响应');
    const headers: string[] = [];
    const urls: string[] = [];
    const urlSeen: Set<string> = new Set<string>();
    let bodyCount: number = 0;
    for (let i = 0; i < redactedRows.length; i++) {
      if (typeof redactedRows[i] !== 'object' || redactedRows[i] === null || Array.isArray(redactedRows[i])) {
        continue;
      }
      const row: Record<string, Object> = redactedRows[i] as Record<string, Object>;
      const url: string = optString(row, 'url');
      if (url.trim().length > 0 && !urlSeen.has(url)) {
        urlSeen.add(url);
        urls.push(url);
      }
      const responseHeaders: Object | undefined = row['responseHeaders'];
      if (responseHeaders !== undefined && responseHeaders !== null
        && JSON.stringify(responseHeaders).trim().length > 0) {
        headers.push('== ' + optString(row, 'method', 'GET') + ' ' + url + ' ==');
        headers.push(JSON.stringify(responseHeaders));
        headers.push('');
      }
      const body: string = optString(row, 'responseBody');
      if (body.trim().length > 0) {
        bodyCount++;
        writeText('4-net-live/' + String(i + 1) + '.body', body, '真实响应正文');
      }
    }
    if (replay.length > 0) {
      writeText('4-net-replay-withparam/manifest.json', JSON.stringify(replay), '基于已观察 POST 请求的重放结果');
    }
    if (weeks.length > 0) {
      writeText('4-net-replay-weeks/manifest.json', JSON.stringify(weeks), '基于已观察周参数的 1..25 周重放计划');
    }
    writeText('6-logs/network-live.json', JSON.stringify(redactedRows), '机器可读运行时网络记录');
    writeText('6-logs/all-urls.txt', urls.join('\n'), '运行时发现的 URL');
    if (headers.length > 0) {
      writeText('6-logs/response-headers.txt', headers.join('\n') + '\n', '运行时响应头汇总');
    }
    // 4-downloads: Android 记元数据 + 实体前 2MB; ArkWeb 只有元数据 (头注释平台差异)
    if (session.downloadsText.split('\n').length > 2) {
      writeText('4-downloads/manifest.txt', session.downloadsText, 'WebView 下载元数据');
    }
    const har: string | null = buildHar(redactedRows);
    if (har !== null) {
      writeText('6-logs/capture.har', har, 'HAR 1.2 网络回放文件');
    }
    const collectionSummary: Record<string, Object> = {};
    collectionSummary['networkRecords'] = redactedRows.length;
    collectionSummary['replayRecords'] = replay.length;
    collectionSummary['weekPlans'] = weeks.length;
    collectionSummary['responseBodies'] = bodyCount;
    writeText('6-logs/collection-summary.json', JSON.stringify(collectionSummary, null, 2) + '\n', '机器可读采集汇总');

    // env/device.txt (kt writeEnvironment; 平台字段对位见头注释)
    const env: string[] = [];
    env.push('# Device / WebView Environment');
    env.push('sdk=' + String(deviceInfo.sdkApiVersion) + ' release=' + deviceInfo.osFullName
      + ' device=' + deviceInfo.productModel + ' model=' + deviceInfo.productModel
      + ' manufacturer=' + deviceInfo.brand);
    env.push('appPackage=com.lingion.sleepy');
    env.push('webviewPackage=(none) webviewVersion=(none)');
    writeText('env/device.txt', env.join('\n') + '\n', '设备/Android SDK/WebView 实现版本');

    // 6-logs/collect-log.txt (kt buildCollectLog)
    const collect: string[] = [];
    collect.push('# Session: ' + session.sessionId);
    collect.push('# Collected ' + String(manifest.length) + ' entries');
    collect.push('');
    for (const row of manifest) {
      collect.push('+ collected ' + row.path);
    }
    writeText('6-logs/collect-log.txt', collect.join('\n') + '\n', '采集过程逐文件日志(时间序, 对标桌面 collector)');

    // INDEX.txt (kt writeIndex, 文案逐字)
    const index: string[] = [];
    index.push('Sleepy JW Diagnostic Package (sleepy-android)');
    index.push('session=' + session.sessionId);
    index.push('');
    index.push('== 目录说明 ==');
    index.push('summary.txt  状态/锚点/帧路径/重试/hint/学校/版本');
    index.push('frames/      所有可达 frame 的 outerHTML 原文');
    index.push('dom-inventory.txt  DOM 可点元素清单(失败时反循救命)');
    index.push('netlog.txt   全程网络请求 + 请求头/响应头/重定向标记');
    index.push('console.txt  WebView console 输出');
    index.push('cookies-full.txt  Cookie 名称清单(值已脱敏,排查登录态)');
    index.push('5-storage/  Web Storage(sessionStorage + localStorage)键值(凭据值已脱敏)');
    index.push('2-inline/links.json  页面链接全集 + select 下拉枚举(学期码)');
    index.push('env/device.txt  SDK/包名/WebView 实现版本');
    index.push('');
    index.push('== 文件清单 (path | 说明) ==');
    for (const row of manifest) {
      index.push(row.path + '  |  ' + row.desc);
    }
    index.push('');
    index.push('== 自查提示 ==');
    index.push('接口响应/页面可能含你的姓名/学号;提交前搜索并按需改成 XXX,不影响适配。凭据值已由应用自动脱敏。');
    entries.push(new ZipEntry('INDEX.txt', utf8Encode(index.join('\n') + '\n')));

    return zipStore(entries, Date.now());
  }
}

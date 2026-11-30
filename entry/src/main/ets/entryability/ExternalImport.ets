/**
 * ExternalImport — 外部内容接收链路(对齐 Android ImportReceiverActivity.kt + OpenJsonAlias intent-filter)
 *
 * Android 真源通路:
 *   外部 app(文件管理器 / 邮件附件 / 别的课表 app)用 ACTION_VIEW 打开课表文件
 *   → OpenJsonAlias intent-filter(application/json、text/plain、text/html、application/xhtml+xml、
 *     text/calendar、text/x-vcalendar、text/csv、text/comma-separated-values、text/xml、application/xml)
 *   → ImportReceiverActivity 读 URI 文本 → MainActivity.pendingImportText
 *   → ImportSheet 弹导入预览 → 用户确认导入
 *
 * 鸿蒙通路(两条, 都落到本模块的待消费槽):
 *   A. 打开方式(viewData, 对齐 ACTION_VIEW):
 *     文件管理器/邮件 用 ohos.want.action.viewData 打开课表文件
 *     → module.json5 skills 命中 EntryAbility → want.uri → 发布到 URI 槽
 *   B. 分享(sendData, 对齐「别的 app / 网页分享课表文本进来」):
 *     系统分享面板按 skills 里的 type(MIME) 匹配到本 app → 拉起 EntryAbility
 *     → want.action = ohos.want.action.sendData
 *     → systemShare.getSharedData(want) 读 SharedRecord: 有 content 的当文本, 有 uri 的当文件
 *     (本工具链 skills.uris 只支持 type-only 项, utd 字段 hvigor 校验不过, 见构建实测)
 *
 * 共同后续: handleExternalImportWant 发布到待消费槽
 * → EntryAbility 在页栈就绪后调 openExternalImportPage 推 pages/imports/ExternalImportPage
 * → 页面取走文本/URI → ImportSheet.externalText → 自动解析进导入预览 → 用户确认落库
 *
 * ══ EntryAbility 接线(EntryAbility.ets 归另一个代理; 本文件提供全部入口函数, 接线共 3 处) ══
 *   onCreate(want):
 *     handleExternalImportWant(want).catch(...);                    // 只发布, 不开页
 *   onWindowStageCreate 的 loadContent 回调成功分支:
 *     openExternalImportPage(this.context);                         // 冷启动: 页栈就绪后推页
 *   onNewWant(want):
 *     handleExternalImportWant(want)
 *       .then((): void => { return openExternalImportPage(this.context); })
 *       .catch(...);                                                // 热启动: 发布完再开页
 *
 * 竞态设计: openExternalImportPage 先排空在途的 handleExternalImportWant 再查待消费槽 ——
 * getSharedData 是跨进程 IPC, 完成时机可能晚于 loadContent 回调, 不排空会丢冷启动链路。
 * 非 import want 会清空待消费槽: 正常启动绝不误弹导入页(对齐 Android 正常启动无 import extra)。
 *
 * Android 侧 file:// 与 content:// 要分开处理(Scoped Storage 会 EACCES);
 * 鸿蒙侧文件 URI 直接交给 fileIo 打开即可, fileIo.openSync 的文档明确写了
 * "Application sandbox path or file URI of the file to open"。
 */
import { common, Want, Context } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { systemShare } from '@kit.ShareKit';
import { prefsContextOrNull } from '../utils/AppPrefs';

/** 用户可见的导入错误文案 — 经资源系统按当前语言取; 资源不可用时返回空串 */
function impError(name: string): string {
  const ctx: Context | null = prefsContextOrNull();
  if (ctx === null) {
    return '';
  }
  try {
    return ctx.resourceManager.getStringByNameSync(name);
  } catch (e) {
    return '';
  }
}

/** 外部导入页的路由地址 — 与 main_pages.json 里注册的页面路径必须一致 */
export const EXTERNAL_IMPORT_PAGE_URL: string = 'pages/imports/ExternalImportPage';

/**
 * 单个导入文件的大小上限 — 5MB。
 * 超过就当成二进制文件拒掉(对齐 Android 不注册 octet-stream/pdf/zip 等二进制 MIME 的意图)。
 */
const MAX_IMPORT_BYTES: number = 5 * 1024 * 1024;

/** Want action — 打开文件, 对齐 Android ACTION_VIEW */
const ACTION_VIEW_DATA: string = 'ohos.want.action.viewData';
/** Want action — 系统分享面板 (Share Kit 接收端同一 action) */
const ACTION_SEND_DATA: string = 'ohos.want.action.sendData';
/** 旧式 sendData 文件流参数键 (wantConstant.PARAMS_STREAM; deprecated since 9 但仍是线上协议) */
const PARAMS_STREAM: string = 'ability.params.stream';

/** 待消费的外部导入 URI — 冷启动时 EntryAbility 先发布, 页面后取 */
let pendingUri: string = '';
/** 待消费的外部导入文本 — 分享面板直接送来的文本走这里 */
let pendingText: string = '';
/** 在途的 want 解析 — openExternalImportPage 排空它, 消除冷启动发布/推页竞态 */
let inflightExtraction: Promise<boolean> | null = null;

/**
 * 发布外部导入 URI。
 * 只存待消费槽, 不直接弹窗 — 页面由 EntryAbility 压栈, 页面起来后再取 URI 读文件。
 */
export function publishExternalImportUri(uri: string): void {
  pendingUri = uri.trim();
}

/** 有没有待消费的外部导入 URI */
export function hasPendingExternalImport(): boolean {
  return pendingUri.length > 0;
}

/** 取走待消费的外部导入 URI — 取走即清空, 保证同一份文件只被读一次 */
export function takePendingExternalImportUri(): string {
  const uri: string = pendingUri;
  pendingUri = '';
  return uri;
}

/** 发布外部导入文本(分享面板 general.text 记录的 content) */
export function publishExternalImportText(text: string): void {
  pendingText = text.trim();
}

/** 有没有待消费的外部导入文本 */
export function hasPendingExternalImportText(): boolean {
  return pendingText.length > 0;
}

/** 取走待消费的外部导入文本 — 取走即清空 */
export function takePendingExternalImportText(): string {
  const text: string = pendingText;
  pendingText = '';
  return text;
}

/**
 * 读外部文件的文本内容。
 *
 * 读取顺序:
 *   1. openSync — 文件管理器给的是文件 URI(file://docs/...、datashare://...),
 *      fileIo.openSync 的文档写明支持 URI 与应用沙箱路径。
 *   2. readTextSync — openSync 失败时的退路, 适合应用沙箱里的普通路径。
 *
 * 读到的文本会去掉 UTF-8 BOM, 否则 JSON 解析器会因首字符是 BOM 而失败。
 */
export async function readExternalImportText(uri: string): Promise<string> {
  const target: string = uri.trim();
  if (target.length === 0) {
    // 对齐调用方展示: 错误文案走资源 wc_ext_import_no_uri
    throw new Error(impError('wc_ext_import_no_uri'));
  }
  const text: string = readTextFromUri(target);
  if (text.trim().length === 0) {
    throw new Error(impError('wc_ext_import_empty_file'));
  }
  return text;
}

// ══════════════(文件读取实现)══════════════

/** 按 URI 或路径读出文本 — 优先 openSync, 失败再退回 readTextSync */
function readTextFromUri(uri: string): string {
  let opened: fileIo.File | null = null;
  try {
    opened = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
  } catch (e) {
    console.warn('[ExternalImport] openSync failed: ' + String(e));
  }
  if (opened !== null) {
    const file: fileIo.File = opened;
    try {
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size > MAX_IMPORT_BYTES) {
        throw new Error(impError('wc_ext_import_too_large'));
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buffer);
      const bytes: Uint8Array = new Uint8Array(buffer);
      const decoder: util.TextDecoder = new util.TextDecoder('utf-8');
      return stripBom(decoder.decode(bytes));
    } finally {
      fileIo.closeSync(file.fd);
    }
  }
  // 退路: 直接按文本读(应用沙箱路径)
  try {
    return stripBom(fileIo.readTextSync(uri));
  } catch (e) {
    console.error('[ExternalImport] readTextSync failed: ' + String(e));
    throw new Error(impError('wc_ext_import_unreadable'));
  }
}

/** 去掉 UTF-8 BOM — 头部是 BOM 字符时 JSON.parse 会失败 */
function stripBom(text: string): string {
  if (text.length > 0 && text.charCodeAt(0) === 0xFEFF) {
    return text.substring(1);
  }
  return text;
}

/** want 是不是外部导入 want(viewData 打开 / sendData 分享) */
function isImportWant(want: Want): boolean {
  const action: string = want.action ?? '';
  return action === ACTION_VIEW_DATA || action === ACTION_SEND_DATA;
}

/**
 * 从 want 提取课表内容并发布到待消费槽; 有内容返回 true。
 *
 * 优先级: Share Kit 文本记录 > Share Kit 文件记录 > want.uri(viewData) > 旧式 stream 参数。
 * 文本优先于文件: 同一条分享同时带文本和文件时, 文本才是分享者想给的课表内容。
 */
async function extractAndPublish(want: Want): Promise<boolean> {
  const action: string = want.action ?? '';
  let textCandidate: string = '';
  let uriCandidate: string = '';

  // 1) Share Kit 分享数据 — 有 content 的记录当文本, 有 uri 的记录当文件
  if (action === ACTION_SEND_DATA) {
    try {
      const data: systemShare.SharedData = await systemShare.getSharedData(want);
      const records: systemShare.SharedRecord[] = data.getRecords();
      for (const record of records) {
        const content: string = record.content ?? '';
        if (textCandidate.length === 0 && content.trim().length > 0) {
          textCandidate = content;
        }
        const uri: string = record.uri ?? '';
        if (uriCandidate.length === 0 && uri.trim().length > 0) {
          uriCandidate = uri;
        }
        if (textCandidate.length > 0) {
          break;
        }
      }
    } catch (e) {
      console.warn('[ExternalImport] getSharedData failed: ' + String(e));
    }
  }

  // 2) 打开方式直接给文件 uri(viewData) — Share Kit 文件记录为空时才兜底
  const wantUri: string = want.uri ?? '';
  if (uriCandidate.length === 0 && wantUri.trim().length > 0) {
    uriCandidate = wantUri;
  }

  // 3) 旧式 sendData 文件流参数(部分应用不接 Share Kit, 直接 startAbility)
  if (uriCandidate.length === 0) {
    const params: Record<string, Object> | undefined = want.parameters;
    if (params !== undefined) {
      const streamRaw: string = String(params[PARAMS_STREAM] ?? '');
      if (streamRaw.trim().length > 0) {
        uriCandidate = streamRaw;
      }
    }
  }

  if (textCandidate.length > 0) {
    publishExternalImportText(textCandidate);
    return true;
  }
  if (uriCandidate.length > 0) {
    publishExternalImportUri(uriCandidate);
    return true;
  }
  return false;
}

/**
 * EntryAbility 接线点 1/3(onCreate + onNewWant 调用) — 判别 want 是否外部导入,
 * 是则异步提取内容发布到待消费槽。
 *
 * 返回值: 发布了内容 = true; 不是导入 want / 没提取到内容 = false。
 * 非导入 want 顺带清空两个待消费槽: 正常启动绝不误弹导入页。
 */
export function handleExternalImportWant(want: Want): Promise<boolean> {
  if (!isImportWant(want)) {
    return Promise.resolve(false);
  }
  const p: Promise<boolean> = extractAndPublish(want);
  inflightExtraction = p;
  return p;
}

/**
 * EntryAbility 接线点 2/3(冷启动 onWindowStageCreate 的 loadContent 回调) 与
 * 接线点 3/3(热启动 onNewWant 的 .then 里) — 页栈就绪后推导入确认页。
 *
 * 先排空在途的 handleExternalImportWant(getSharedData IPC 晚于 loadContent 回调也不丢链路),
 * 再查两个待消费槽, 有任一非空才推页。
 */
export async function openExternalImportPage(context: common.Context): Promise<void> {
  if (inflightExtraction !== null) {
    const inflight: Promise<boolean> = inflightExtraction;
    inflightExtraction = null;
    try {
      await inflight;
    } catch (e) {
      // 提取失败已在 extractAndPublish 里记日志, 这里只吞掉供排空
    }
  }
  if (!hasPendingExternalImport() && !hasPendingExternalImportText()) {
    return;
  }
  try {
    // 仓内统一惯用法: @kit.ArkUI 的 router 单例 + 内联 {url}(勿给 Router/RouterOptions 写显式类型,
    // @kit.ArkUI 的这两个类型名解析到 @system.router 旧类型, url 字段不存在, 构建实测会挂)
    await router.pushUrl({ url: EXTERNAL_IMPORT_PAGE_URL });
  } catch (e) {
    console.error('[ExternalImport] open import page failed: ' + String(e));
  }
}

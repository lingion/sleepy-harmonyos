/**
 * 对应 Android ui/screen/imports/JwSgAssetInteraction.kt。
 * 拾光异步交互的状态机层 — 原生弹窗由宿主页面(JwWebViewLoginScreen)渲染。
 *
 * 本类只传输用户答案。来源 validator 由 SleepySgShim.respond 在原 WebView 执行;
 * accepted ack 才消费当前请求, 原生点击确认不代表课程已经保存。
 * 宿主在导航、刷新、完成和释放 WebView 时必须调用 cancelSession。
 *
 * 平台差异: Android 用 AlertDialog + EditText + 单选列表; ArkUI 无等价命令式
 * AlertDialog(带输入框/单选), 改为「状态机 + 快照回调」, 弹窗 UI 由宿主页面
 * 以 @State 快照渲染(见 JwWebViewLoginScreen.SgInteractionDialogBuilder)。
 * Android 的主线程约束(Looper)在 ArkUI 单线程事件模型下天然满足。
 */
import { quoteJsString } from './JwSgAssetBridge';
import { sgInputErrorText } from './JwErrorText';
import { localizedText } from '../utils/LocalizedText';

/** Android private enum Kind 等价(字符串常量)。 */
export const SG_KIND_ALERT: string = 'alert';
export const SG_KIND_PROMPT: string = 'prompt';
export const SG_KIND_SELECTION: string = 'selection';

/** Android Request data class 等价。 */
class SgRequest {
  sessionId: string = '';
  id: number = 0;
  kind: string = SG_KIND_ALERT;
  title: string = '';
  content: string = '';
  confirmText: string = '';
  tip: string = '';
  defaultText: string = '';
  items: string[] = [];
  defaultSelectedIndex: number = -1;
}

/** Android Active data class 等价。 */
class ActiveState {
  request: SgRequest;
  selectedIndex: number;
  attemptId: number = 0;
  submitting: boolean = false;
  error: string = '';
  errorVisible: boolean = false;

  constructor(request: SgRequest, selectedIndex: number) {
    this.request = request;
    this.selectedIndex = selectedIndex;
  }
}

/** 弹窗视图快照 — 宿主页面按此渲染, 与 ActiveState 解耦。 */
export interface SgDialogSnapshot {
  sessionId: string;
  requestId: number;
  kind: string;
  title: string;
  content: string;
  confirmText: string;
  tip: string;
  defaultText: string;
  items: string[];
  selectedIndex: number;
  submitting: boolean;
  error: string;
  errorVisible: boolean;
}

/** Android Context.findActivity 的 Activity 离场判据等价: 宿主以 alive 标记传入。 */
export class JwSgAssetInteraction {
  private sessionId: string | null = null;
  private queue: SgRequest[] = [];
  private seenRequests: Set<number> = new Set<number>();
  private active: ActiveState | null = null;
  private waiting: boolean = false;
  /** Android requireMainThread 的宿主对应物: evaluate 注入(webController.runJavaScript)。 */
  private readonly evaluate: (js: string) => void;
  private readonly onWaitingChanged: (waiting: boolean) => void;
  private readonly onSessionCancelled: () => void;
  /** 快照推送回调 — 宿主把它写进 @State 驱动弹窗渲染。 */
  onSnapshot: (snapshot: SgDialogSnapshot | null) => void = (): void => {
  };

  constructor(evaluate: (js: string) => void,
    onWaitingChanged: (waiting: boolean) => void,
    onSessionCancelled: () => void) {
    this.evaluate = evaluate;
    this.onWaitingChanged = onWaitingChanged;
    this.onSessionCancelled = onSessionCancelled;
  }

  /** Android beginSession: 清空旧会话后登记新会话。 */
  beginSession(sessionId: string): void {
    if (sessionId.trim().length === 0) {
      throw new Error('A session ID is required');
    }
    this.cancelSession();
    this.sessionId = sessionId;
  }

  /** JS 桥 onSgInteraction 入口 — 解析失败静默丢弃(与 Android parse null 同)。 */
  handleRequest(json: string): void {
    const request: SgRequest | null = SgRequestParse.parse(json);
    if (request === null) {
      return;
    }
    if (this.sessionId === null || request.sessionId !== this.sessionId
      || this.seenRequests.has(request.id)) {
      return;
    }
    this.seenRequests.add(request.id);
    this.queue.push(request);
    this.showNext();
  }

  /** JS 桥 onSgInteractionAcknowledged 入口 — 只认当前 active 的最新 attempt。 */
  handleAcknowledged(json: string): void {
    const current: ActiveState | null = this.active;
    if (current === null) {
      return;
    }
    let ack: Record<string, Object> | null = null;
    try {
      ack = JSON.parse(json) as Record<string, Object>;
    } catch (e) {
      return;
    }
    if (ack === null) {
      return;
    }
    const session: Object | undefined = ack['sessionId'];
    if (typeof session !== 'string' || session !== this.sessionId) {
      return;
    }
    if (positiveId(ack['requestId']) !== current.request.id
      || positiveId(ack['attemptId']) !== current.attemptId
      || !current.submitting) {
      return;
    }
    const acceptedValue: Object | undefined = ack['accepted'];
    if (acceptedValue === true) {
      this.releaseDialog();
      this.showNext();
    } else {
      current.submitting = false;
      const errorValue: Object | undefined = ack['error'];
      const message: string = typeof errorValue === 'string' && (errorValue as string).length > 0
        ? sgInputErrorText(errorValue as string) : localizedText('jw_fetch_format_error', '抓取返回格式异常');
      current.error = message;
      current.errorVisible = true;
      this.updateControls(current);
      this.updateWaiting();
    }
  }

  /** Android cancelSession: 外部清理不回调 onSessionCancelled, 避免递归。 */
  cancelSession(): void {
    const oldSession: string | null = this.sessionId;
    this.sessionId = null;
    const pending: SgRequest[] = [];
    const activeRef: ActiveState | null = this.active;
    if (activeRef !== null) {
      pending.push(activeRef.request);
    }
    for (const request of this.queue) {
      pending.push(request);
    }
    const activeAttempt: number = activeRef === null ? 0 : activeRef.attemptId + 1;
    this.queue = [];
    this.seenRequests.clear();
    this.releaseDialog();
    this.updateWaiting();
    if (oldSession !== null) {
      for (let i: number = 0; i < pending.length; i++) {
        const request: SgRequest = pending[i];
        // 页面可能已销毁, 取消只是尽力回传, 不能阻止引用被清理。
        try {
          const attempt: number = i === 0 && activeRef !== null ? activeAttempt : 1;
          this.reply(request, attempt, request.kind === SG_KIND_ALERT ? false : null);
        } catch (e) {
        }
      }
    }
  }

  /** UI: 用户在弹窗里改选了单选项(仅 selection 请求, 且未在提交中)。 */
  selectIndex(index: number): void {
    const current: ActiveState | null = this.active;
    if (current === null || current.submitting
      || current.request.kind !== SG_KIND_SELECTION) {
      return;
    }
    if (index < 0 || index >= current.request.items.length) {
      return;
    }
    current.selectedIndex = index;
    current.errorVisible = false;
    this.updateControls(current);
  }

  /** UI: 点确认(alert/prompt 输入/selection 已选项)。返回 false = 未受理。 */
  submit(answer: string | boolean | number | null): boolean {
    const current: ActiveState | null = this.active;
    if (current === null || current.submitting || this.sessionId !== current.request.sessionId) {
      return false;
    }
    if (current.request.kind === SG_KIND_PROMPT && typeof answer !== 'string') {
      return false;
    }
    current.attemptId += 1;
    current.submitting = true;
    current.errorVisible = false;
    this.updateControls(current);
    // 等待 JS 校验时继续计时, 不能让丢失 ack 无限暂停执行预算。
    this.updateWaiting();
    // 宿主恢复预算时可能同步结束已超时的会话, 不能再发送刚才的确认值。
    if (this.active !== current || this.sessionId !== current.request.sessionId) {
      return false;
    }
    try {
      this.reply(current.request, current.attemptId, answer);
    } catch (e) {
      this.cancelFromDialog();
      return false;
    }
    return true;
  }

  /** UI: 点取消/关闭弹窗 → 结束会话并通知宿主。 */
  cancelFromDialog(): void {
    if (this.sessionId === null) {
      return;
    }
    this.cancelSession();
    this.onSessionCancelled();
  }

  /** UI: 查询确认按钮可用性(与 Android updateControls 同语义)。 */
  isConfirmEnabled(): boolean {
    const current: ActiveState | null = this.active;
    if (current === null) {
      return false;
    }
    const notSubmitting: boolean = !current.submitting;
    const selectionReady: boolean = current.request.kind !== SG_KIND_SELECTION
      || current.selectedIndex >= 0;
    return notSubmitting && selectionReady;
  }

  private showNext(): void {
    if (this.active !== null) {
      return;
    }
    const request: SgRequest | undefined = this.queue.shift();
    if (this.sessionId === null || request === undefined) {
      this.updateWaiting();
      return;
    }
    const selected: number =
      request.defaultSelectedIndex >= 0 && request.defaultSelectedIndex < request.items.length
        ? request.defaultSelectedIndex : -1;
    const state: ActiveState = new ActiveState(request, selected);
    this.active = state;
    this.updateControls(state);
    this.updateWaiting();
  }

  private reply(request: SgRequest, attemptId: number, value: string | boolean | number | null): void {
    let encoded: string;
    if (value === null) {
      encoded = 'null';
    } else if (typeof value === 'string') {
      encoded = quoteJsString(value as string);
    } else if (typeof value === 'boolean' || typeof value === 'number') {
      encoded = String(value);
    } else {
      throw new Error('Unsupported interaction answer');
    }
    this.evaluate('window.SleepySgShim && window.SleepySgShim.respond('
      + quoteJsString(request.sessionId) + ',' + request.id + ',' + attemptId + ',' + encoded + ');');
  }

  private updateControls(current: ActiveState): void {
    this.pushSnapshot(current);
  }

  private releaseDialog(): void {
    this.active = null;
    this.pushSnapshot(null);
  }

  private updateWaiting(): void {
    const next: boolean = this.active !== null && !this.active.submitting;
    if (next !== this.waiting) {
      this.waiting = next;
      this.onWaitingChanged(next);
    }
  }

  private pushSnapshot(current: ActiveState | null): void {
    if (current === null) {
      this.onSnapshot(null);
      return;
    }
    const snapshot: SgDialogSnapshot = {
      sessionId: current.request.sessionId,
      requestId: current.request.id,
      kind: current.request.kind,
      title: current.request.title,
      content: current.request.content,
      confirmText: current.request.confirmText,
      tip: current.request.tip,
      defaultText: current.request.defaultText,
      items: current.request.items,
      selectedIndex: current.selectedIndex,
      submitting: current.submitting,
      error: current.error,
      errorVisible: current.errorVisible,
    };
    this.onSnapshot(snapshot);
  }
}

/** Android Request.parse companion 等价(解析失败 → null)。 */
class SgRequestParse {
  static parse(json: string): SgRequest | null {
    let obj: Record<string, Object>;
    try {
      const parsed: Object = JSON.parse(json) as Object;
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return null;
      }
      obj = parsed as Record<string, Object>;
    } catch (e) {
      return null;
    }
    const sessionValue: Object | undefined = obj['sessionId'];
    if (typeof sessionValue !== 'string' || (sessionValue as string).trim().length === 0) {
      return null;
    }
    const id: number | null = positiveId(obj['requestId']);
    if (id === null) {
      return null;
    }
    const rawKindValue: Object | undefined = obj['kind'];
    if (typeof rawKindValue !== 'string') {
      return null;
    }
    const rawKind: string = rawKindValue as string;
    let kind: string;
    if (rawKind === SG_KIND_ALERT) {
      kind = SG_KIND_ALERT;
    } else if (rawKind === SG_KIND_PROMPT) {
      kind = SG_KIND_PROMPT;
    } else if (rawKind === 'singleSelection' || rawKind === SG_KIND_SELECTION) {
      kind = SG_KIND_SELECTION;
    } else {
      return null;
    }
    const items: string[] = [];
    if (kind === SG_KIND_SELECTION) {
      let arrayValue: Object | undefined = obj['items'];
      if (arrayValue === undefined || arrayValue === null) {
        const raw: Object | undefined = obj['itemsJsonString'];
        if (typeof raw === 'string') {
          try {
            arrayValue = JSON.parse(raw as string) as Object;
          } catch (e) {
            return null;
          }
        }
      }
      if (arrayValue === undefined || arrayValue === null || !Array.isArray(arrayValue)) {
        return null;
      }
      const arr: Object[] = arrayValue as Object[];
      if (arr.length === 0) {
        return null;
      }
      for (const item of arr) {
        if (typeof item !== 'string') {
          return null;
        }
        items.push(item as string);
      }
    }
    let selected: number = -1;
    const selectedValue: Object | undefined = obj['defaultSelectedIndex'];
    if (typeof selectedValue === 'number' && Number.isFinite(selectedValue as number)
      && Number.isInteger(selectedValue as number)) {
      selected = selectedValue as number;
    }
    const request: SgRequest = new SgRequest();
    request.sessionId = sessionValue as string;
    request.id = id;
    request.kind = kind;
    request.title = typeof obj['title'] === 'string' ? obj['title'] as string : '';
    request.content = typeof obj['content'] === 'string' ? obj['content'] as string : '';
    request.confirmText = typeof obj['confirmText'] === 'string' ? obj['confirmText'] as string : '';
    request.tip = typeof obj['tip'] === 'string' ? obj['tip'] as string : '';
    request.defaultText = typeof obj['defaultText'] === 'string' ? obj['defaultText'] as string : '';
    request.items = items;
    request.defaultSelectedIndex = selected;
    return request;
  }
}

/** Android positiveId companion 等价: [1, 2^53-1] 内的安全整数。 */
function positiveId(value: Object | undefined): number | null {
  if (typeof value !== 'number') {
    return null;
  }
  const n: number = value as number;
  if (!Number.isFinite(n) || n < 1 || n > 9007199254740991 || !Number.isInteger(n)) {
    return null;
  }
  return n;
}

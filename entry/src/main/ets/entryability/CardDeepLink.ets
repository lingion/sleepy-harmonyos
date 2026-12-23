/**
 * CardDeepLink — 卡片点击深链参数通道
 *
 * 对齐 Android MainActivity.handleDeepLinkIntent()：
 *   - 卡片点击把目标参数带进 app
 *   - MainActivity 在 onCreate / onNewIntent 里读 EXTRA_COURSE_ID
 *   - 查到课程后把 editingCourseFromIntent 置为该课程
 *   - SleepyNavHost 消费 → navigator.openAddCourse(courseId, editing = true)
 *     → 打开课程编辑页
 *
 * 鸿蒙等价：卡片用 postCardAction(action='router') 拉起 EntryAbility，
 * 参数在 want.parameters 里；EntryAbility 读到后写进本模块的通道，
 * MainPage 订阅并执行同样的跳转。
 *
 * 通道为什么是模块级单例而不是 AppStorage：
 *   - EntryAbility 与 MainPage 在同一模块同一进程，模块级状态天然共享，
 *     不依赖装饰器的订阅语义。
 *   - Android 侧用的是 StateFlow（单一可观察状态），模块级「待消费槽 + 订阅者」
 *     与之同构：发布时若有订阅者立即推送，若没有则留在槽里等第一个订阅者取。
 *
 * Android 侧 EXTRA_COURSE_ID 只有一个课程 id；鸿蒙卡片点击除课程 id 外还带
 * target(today/schedule)、day、startNode，用于在没有课程 id 时也能定位到视图。
 *
 * 第二条深链来源是「课程提醒通知」：
 *   Android CourseNotificationScheduler 的每日/明日课程摘要通知用
 *   DailyAgendaActivity.pendingIntent(context, date) 作为 contentIntent,
 *   Intent 的 data 是 "sleepy://daily-agenda/<date>", extra 是 EXTRA_DATE("agenda_date")。
 *   鸿蒙对应 reminderAgentManager 的 WantAgent.uri + WantAgent.parameters,
 *   两者都是 @since 12 的字段, 本项目 compatibleSdkVersion 是 6.0.1(21), 可用。
 *   参数走同一套 readDeepLink 通道, 由 MainPage 推 pages/DailyAgendaPage。
 */

/** 深链目标：今日 */
export const DEEP_LINK_TARGET_TODAY: string = 'today';
/** 深链目标：课表 */
export const DEEP_LINK_TARGET_SCHEDULE: string = 'schedule';
/** 深链目标：每日议程 — 对齐 Android DailyAgendaActivity */
export const DEEP_LINK_TARGET_AGENDA: string = 'agenda';
/**
 * 深链目标：小组件实例配置 — 对齐 Android WidgetConfigureActivity。
 * 字面量与 widgets/WidgetCards.ets 的 WIDGET_CONFIGURE 相同；
 * 这里独立声明避免 entryability 反向依赖 widgets 模块。
 */
export const DEEP_LINK_TARGET_WIDGET_CONFIGURE: string = 'widgetConfigure';

/**
 * 议程日期参数名 — 与 Android DailyAgendaRoute.EXTRA_DATE 同名,
 * 也与 pages/DailyAgendaPage.ets 的 AGENDA_EXTRA_DATE 同名。
 */
export const AGENDA_EXTRA_DATE: string = 'agenda_date';

/**
 * 议程日期参数名(want.parameters 里用) — 通知深链的日期键。
 *
 * 与 AGENDA_EXTRA_DATE 是两个命名空间:
 *   want.parameters['agendaDate']  — 通知点击进 app 时的传输键
 *   router params['agenda_date']  — 推议程页时的页面参数键
 *     (必须叫 agenda_date: Android DailyAgendaRoute.EXTRA_DATE 与
 *      DailyAgendaPage.ets 的 AGENDA_EXTRA_DATE 都是这个名)
 */
export const AGENDA_PARAM_DATE: string = 'agendaDate';

/** 议程深链 uri 前缀 — 对齐 Android DailyAgendaRoute.identity: sleepy://daily-agenda/<date> */
export const AGENDA_URI_PREFIX: string = 'sleepy://daily-agenda/';

/** 深链参数快照 */
export class DeepLinkPayload {
  target: string = '';
  courseId: number = -1;
  day: number = 0;
  startNode: number = 0;
  /** 议程日期 "yyyy-MM-dd" — 仅 target === DEEP_LINK_TARGET_AGENDA 时有值 */
  agendaDate: string = '';
  /** 小组件实例 formId — 仅 target === DEEP_LINK_TARGET_WIDGET_CONFIGURE 时有值 */
  widgetFormId: string = '';

  constructor(target: string, courseId: number, day: number, startNode: number, agendaDate: string = '',
    widgetFormId: string = '') {
    this.target = target;
    this.courseId = courseId;
    this.day = day;
    this.startNode = startNode;
    this.agendaDate = agendaDate;
    this.widgetFormId = widgetFormId;
  }
}

/** 深链订阅回调 */
export type DeepLinkListener = (payload: DeepLinkPayload) => void;

/** 待消费槽：冷启动时 EntryAbility 先发布, MainPage 后订阅 */
let pendingPayload: DeepLinkPayload | null = null;
/** 订阅者列表 */
const listeners: DeepLinkListener[] = [];

/** 系统给卡片路由附带的卡片实例 id 键 (formInfo.FormParam.IDENTITY_KEY) */
const FORM_IDENTITY_KEY: string = 'ohos.extra.param.key.form_identity';

/**
 * 合并卡片路由参数。
 *
 * postCardAction 的 params 到达 UIAbility 时有两种形态: 平铺在 want.parameters,
 * 或整体序列化成 want.parameters.params 这一个 JSON 字符串。两种都要认,
 * 否则点击卡片只会停在首页。显式平铺的键优先。
 */
function mergeCardParams(parameters: Record<string, Object>): Record<string, Object> {
  const packed: Object | undefined = parameters['params'];
  if (packed === undefined || packed === null) {
    return parameters;
  }
  let inner: Record<string, Object> = {};
  if (typeof packed === 'string') {
    try {
      const parsed: Object | null = JSON.parse(packed as string) as Object | null;
      if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
        inner = parsed as Record<string, Object>;
      }
    } catch (e) {
      console.warn('CardDeepLink: params is not JSON: ' + String(e));
    }
  } else if (typeof packed === 'object') {
    inner = packed as Record<string, Object>;
  }
  const merged: Record<string, Object> = {};
  for (const key of Object.keys(inner)) {
    merged[key] = inner[key];
  }
  for (const key of Object.keys(parameters)) {
    merged[key] = parameters[key];
  }
  return merged;
}

/**
 * 从 want.parameters 里读出深链参数；没有可用参数 → null。
 *
 * 议程深链的日期有两个来源, 谁先到谁算:
 *   1. parameters.agendaDate — reminderAgentManager.WantAgent.parameters 里的显式字段
 *   2. want.uri 的 path 段  — "sleepy://daily-agenda/<date>", 对齐 Android Intent.data
 *      (Android 的 DailyAgendaActivity 用 putExtra(EXTRA_DATE) 传日期,
 *       同时 setData(Uri.parse(identity(date))); 鸿蒙两边都带, 互为冗余)
 */
export function readDeepLink(want: Object): DeepLinkPayload | null {
  if (want === undefined || want === null) {
    return null;
  }
  const params = (want as Record<string, Object>)['parameters'];
  const map: Record<string, Object> = mergeCardParams(params !== undefined && params !== null
    ? params as Record<string, Object>
    : {});
  const target: string = String(map['target'] ?? '');
  const courseId: number = Number(map['courseId'] ?? -1);
  const day: number = Number(map['day'] ?? 0);
  const startNode: number = Number(map['startNode'] ?? 0);
  const widgetFormId: string = String(map['widgetFormId'] ?? map[FORM_IDENTITY_KEY] ?? '');
  const hasTarget: boolean = target.length > 0;
  const hasCourse: boolean = !isNaN(courseId) && courseId > 0;

  // 议程日期: parameters 优先, 否则从 uri 的 path 段解析
  const agendaDate: string = resolveAgendaDate(map, want);

  if (!hasTarget && !hasCourse && agendaDate.length === 0) {
    return null;
  }
  const resolvedTarget: string = hasTarget
    ? target
    : (agendaDate.length > 0 ? DEEP_LINK_TARGET_AGENDA : DEEP_LINK_TARGET_SCHEDULE);
  return new DeepLinkPayload(
    resolvedTarget,
    hasCourse ? courseId : -1,
    isNaN(day) ? 0 : day,
    isNaN(startNode) ? 0 : startNode,
    agendaDate,
    widgetFormId);
}

/**
 * 议程日期解析 — 对齐 Android DailyAgendaRoute.parse。
 *
 * 只接受 "yyyy-MM-dd"; 非法格式返回空串(调用方按"无日期"处理)。
 * 不做正则匹配, 拆段后逐段校验, 避免 ArkTS 正则字面量限制。
 */
function resolveAgendaDate(map: Record<string, Object>, want: Object): string {
  const explicit: string = String(map[AGENDA_PARAM_DATE] ?? map[AGENDA_EXTRA_DATE] ?? '');
  if (isValidAgendaDate(explicit)) {
    return explicit;
  }
  const uri: string = String((want as Record<string, Object>)['uri'] ?? '');
  if (uri.indexOf(AGENDA_URI_PREFIX) !== 0) {
    return '';
  }
  const tail: string = uri.substring(AGENDA_URI_PREFIX.length);
  const slash: number = tail.indexOf('/');
  const candidate: string = slash >= 0 ? tail.substring(0, slash) : tail;
  return isValidAgendaDate(candidate) ? candidate : '';
}

/** "yyyy-MM-dd" 合法性校验 — 对齐 Android LocalDate.parse 的容错口径 */
function isValidAgendaDate(text: string): boolean {
  if (text.length !== 10) {
    return false;
  }
  const parts: string[] = text.split('-');
  if (parts.length !== 3) {
    return false;
  }
  if (parts[0].length !== 4 || parts[1].length !== 2 || parts[2].length !== 2) {
    return false;
  }
  for (const p of parts) {
    for (let i: number = 0; i < p.length; i++) {
      const code: number = p.charCodeAt(i);
      if (code < 48 || code > 57) {
        return false;
      }
    }
  }
  const year: number = Number(parts[0]);
  const month: number = Number(parts[1]);
  const day: number = Number(parts[2]);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return false;
  }
  const probe: Date = new Date(year, month - 1, day);
  return probe.getFullYear() === year && probe.getMonth() === month - 1 && probe.getDate() === day;
}

/**
 * 发布一条深链。
 *
 * 有订阅者 → 立即回调, 不留待消费槽(避免页面重建后重复消费同一条);
 * 无订阅者 → 留在待消费槽, 供第一个订阅者取。
 */
export function publishDeepLink(payload: DeepLinkPayload): void {
  if (listeners.length === 0) {
    pendingPayload = payload;
    return;
  }
  // 复制一份再遍历: 回调里可能会注销自己
  const snapshot: DeepLinkListener[] = listeners.slice();
  for (const listener of snapshot) {
    try {
      listener(payload);
    } catch (e) {
      console.error('CardDeepLink: listener failed: ' + String(e));
    }
  }
}

/** 订阅深链；返回退订函数 */
export function subscribeDeepLink(listener: DeepLinkListener): () => void {
  listeners.push(listener);
  return (): void => {
    const index: number = listeners.indexOf(listener);
    if (index >= 0) {
      listeners.splice(index, 1);
    }
  };
}

/**
 * 取走待消费槽里的深链（冷启动路径：EntryAbility 先发布, MainPage 后订阅）。
 * 没有待消费的深链 → null。
 */
export function takePendingDeepLink(): DeepLinkPayload | null {
  const payload: DeepLinkPayload | null = pendingPayload;
  pendingPayload = null;
  return payload;
}

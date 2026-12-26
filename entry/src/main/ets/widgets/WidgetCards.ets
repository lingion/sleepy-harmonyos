/**
 * WidgetCards — Form Kit desktop cards (matches form_config.json registrations)
 *
 * 4 card component structs:
 *   TodayWidgetCard    (2×2) — today's course list
 *   WeekGridWidgetCard (4×4, 2×4) — 7-column time grid
 *   TwoDayWidgetCard   (2×4) — today + tomorrow
 *   WeekListWidgetCard (4×4) — 7-column capsule list
 *
 * Data is provided by ScheduleWidget (FormExtensionAbility)
 * via @LocalStorageProp bindings.
 *
 * Visuals 1:1 from Kotlin WidgetContent.kt / TodayWidget.kt / WeekListWidget.kt / etc.
 */

import { textColorOnHex } from '../utils/CourseColorUtil';
import { displayNameOf } from '../utils/CourseDisplayUtil';
import { Span, verticalSegments } from '../utils/GridSeparatorGeometry';
import { UIContext, MeasureUtils } from '@ohos.arkui.UIContext';
import { withAlpha } from '../utils/HolidayGrey';
import {
  tokenizeName, unifiedFontSizePx, layoutVerticalName,
  TextMeasurer, NameToken, VerticalCardSpec, VerticalLayout, VerticalItem,
  TT_CJK, ELLIPSIS_VERTICAL, ELLIPSIS_HORIZONTAL
} from '../utils/VerticalText';
import {
  window as fixedWindow, entriesOfCourses, WinCourseInput,
  WindowEntry, WindowResult, WindowStatus, WindowMode, FOOTER_H_DP, parseClockRange
} from './FixedWindowCore';
import {
  courseTextColorFor, courseBlockBg, markerHeightVp, fillAlphaFromPayload,
  separatorHex, columnSeparatorHex, bottomBarWideFits,
  MINIMAL_SHADOW_RADIUS, MINIMAL_SHADOW_COLOR
} from './TodayWidgetAppearance';
import { todayDayTitle, courseCountText } from './WidgetData';

/** 今日卡课程行模板高 (vp) — 对齐 Android TodayRowGeometry.ROW_H_DP 30dp; FIXED 窗口行高 */
const TODAY_ROW_H_VP: number = 30;

/** 给主题色叠一个透明通道, 返回 #AARRGGBB */
function withAlphaPrefix(alpha: string, hex: string): string {
  const body: string = hex.replace('#', '');
  // 外观米白墨色本身是 8 位, 先剥掉原透明通道再叠加, 否则拼出 10 位非法色值
  const rgb: string = body.length === 8 ? body.substring(2) : body;
  return '#' + alpha + rgb.toUpperCase();
}

/** 周网格教室角标预留带 (vp) — 对齐 Android WeekGridWidgetProvider: roomReserveH = min(nameMin*0.7, availCardH*0.35), nameMin=11, 卡内 pad 4×2 */
function gridRoomReserve(cardH: number, hasRoom: boolean): number {
  if (!hasRoom) return 0;
  const availCardH: number = Math.max(cardH - 8, 0);
  return Math.min(11 * 0.7, availCardH * 0.35);
}
/** 今日卡行距 (vp) — 对齐 Android TodayRowGeometry.ROW_GAP_DP 4dp */
const TODAY_ROW_GAP_VP: number = 4;
/** 两日卡课程行高 (vp) — 行体约 36vp (5+5 padding + 双行文字) + 行距 6vp 折叠 */
const TWODAY_ROW_VP: number = 42;
/** 两日卡分栏 — 课程块高 / 栏内堆叠间距 / 行距 (vp), 与 Android renderTwoDayRegular 36/3/6 同源 */
const TWODAY_ITEM_VP: number = 36;
const TWODAY_STACK_GAP_VP: number = 3;
const TWODAY_ROW_GAP_VP: number = 6;
/** WeekList 课程行步距 (vp) — 16vp 行体 + 3vp 尾间隔 (Android computeWeekListWindows 行高 19dp 同构, 窗口按步距计) */
const WEEKLIST_ROW_VP: number = 19;
/** WeekList 页脚高 (vp) — Android computeWeekListWindows footerH 19dp 同构 */
const WEEKLIST_FOOTER_VP: number = 19;

// ═══════════════════════════════════════════════════════
// 卡片点击路由
//
// 对齐 Android WidgetRoutes.kt: 小组件点击 → 打开 app (MainActivity)。
// 鸿蒙用 FormKit 的 FormLink 组件做这件事:
//   - action 'router' : 直接拉起目标 UIAbility(系统处理, 不依赖扩展进程回调)
//   - action 'message' : 事件送到 FormExtensionAbility.onFormEvent, 由扩展侧带参拉起 app
//
// API 查证:
//   /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/component/form_link.d.ts
//     - FormLinkOptions { action: string('router'|'message'), bundleName?, moduleName?,
//                         abilityName?, uri?, params?: Object }
//   /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/api/@ohos.app.form.FormExtensionAbility.d.ts
//     - onFormEvent(formId: string, message: string)
// ═══════════════════════════════════════════════════════

/** 卡片点击跳转目标 */
export const CARD_TARGET_TODAY: string = 'today';
export const CARD_TARGET_SCHEDULE: string = 'schedule';

// ── 今日卡日期导航 (Android TodayWidget ACTION_PREV/NEXT/RESET_DAY 1:1) ──
export const TODAY_NAV_PREV: string = 'today_nav_prev';
export const TODAY_NAV_NEXT: string = 'today_nav_next';
export const TODAY_NAV_RESET: string = 'today_nav_reset';
export const WIDGET_CONFIGURE: string = 'widgetConfigure';

// ── 导航按钮矢量几何 (Android WidgetBitmapRenderers.renderNavTriangle/renderNavRefresh 同源) ──
// 图形用 SVG 资源: Path 按像素解释且不随 Shape 的 fill 上色, 深色下会变成看不见的黑色。
const NAV_BUTTON_W: string = '40vp';
const NAV_BUTTON_H: string = '28vp';
const NAV_BUTTON_INNER_W: string = '32vp';
const NAV_BUTTON_INNER_H: string = '22vp';

/** 拉起 app 用的 Ability 标识 — 对齐 module.json5 / AppScope/app.json5 */
export const FORM_BUNDLE_NAME: string = 'com.lingion.sleepy';
export const FORM_MODULE_NAME: string = 'entry';
export const FORM_ABILITY_NAME: string = 'EntryAbility';

/** 卡片点击携带的参数 */
export class CardLinkParams {
  /** CARD_TARGET_TODAY / CARD_TARGET_SCHEDULE */
  target: string = '';
  /** 课程 id, -1 = 无具体课程 */
  courseId: number = -1;
  /** 星期几 1=周一, 0 = 无 */
  day: number = 0;
  /** 开始节次, 0 = 无 */
  startNode: number = 0;
}

/** 解析卡片点击参数; 非法输入 → null */
export function parseCardEvent(message: string): CardLinkParams | null {
  if (!message) return null;
  try {
    const obj: Record<string, Object> = JSON.parse(message) as Record<string, Object>;
    const target: string = (obj['target'] as string) || '';
    if (!isCardTarget(target)) return null;
    const p = new CardLinkParams();
    p.target = target;
    p.courseId = (obj['courseId'] as number) ?? -1;
    p.day = (obj['day'] as number) ?? 0;
    p.startNode = (obj['startNode'] as number) ?? 0;
    return p;
  } catch (e) {
    console.error('WidgetCards: parseCardEvent failed', e);
    return null;
  }
}

/** 卡片事件目标白名单 — 跳转目标 + 今日卡导航动作 */
export function isCardTarget(target: string): boolean {
  return target === CARD_TARGET_TODAY || target === CARD_TARGET_SCHEDULE
    || target === TODAY_NAV_PREV || target === TODAY_NAV_NEXT || target === TODAY_NAV_RESET
    || target === WIDGET_CONFIGURE;
}

/** postCardAction 的 message action 对象 (导航事件 → FormExtensionAbility.onFormEvent) */
export class CardMessageAction {
  action: string = 'message';
  params: CardActionParams = new CardActionParams();
}

/** 卡片动作消息 — postCardAction message 事件 → ScheduleWidget.onFormEvent (导航不拉起 App) */
export function postCardMessage(component: Object, target: string): void {
  try {
    const params = new CardActionParams();
    params.target = target;
    const action = new CardMessageAction();
    action.params = params;
    postCardAction(component, action);
  } catch (e) {
    console.error('WidgetCards: postCardMessage failed', e);
  }
}

/** 构造卡片点击参数(JSON 字符串, 便于 onFormEvent 侧解析) */
export function buildCardParams(target: string, courseId: number, day: number, startNode: number): string {
  const p = new CardLinkParams();
  p.target = target;
  p.courseId = courseId;
  p.day = day;
  p.startNode = startNode;
  return JSON.stringify(p);
}

// ═══════════════════════════════════════════════════════════════
// 课程块文字色 — 按底色亮度自适应
//
// 对齐 Android CourseColorUtil.textColorOn (决策 D5-13):
//   深色底 (BT.601 亮度 < 0.5) → 白字;
//   浅色底 + 深色主题 → 黑字;
//   浅色底 + 浅色主题 → onSurface。
//
// 鸿蒙小组件此前固定用 scheme.onSurface —— 派生档把课色推到深色区间后,
// 浅色字会糊在深色课程块上 (Android 的 Canvas 渲染路径有做亮度自适应)。
//
// 注: 周网格卡片用的是另一条规则 (Android isDarkOn, 阈值 0.55),
//     在 ScheduleWidget 装载点算好随 isDarkOn 字段下发, 不走本函数。
// ═══════════════════════════════════════════════════════════════

/**
 * 课程块文字色 — 底色深 → 白字; 底色浅 → 主题 onSurface。
 * @param bg 课程块底色 (hex)
 * @param isDark 当前是否深色主题
 * @param onSurface 主题 onSurface
 */
export function widgetCourseTextColor(bg: string, isDark: boolean, onSurface: string): string {
  return textColorOnHex(bg, isDark, onSurface);
}

/** 卡片跳转 action 的 params — 结构对齐 SDK FormLinkOptions.params */
export class CardActionParams {
  target: string = '';
  courseId: number = -1;
  day: number = 0;
  startNode: number = 0;
  /** 卡片实例 id — 仅 target === WIDGET_CONFIGURE 时有值, 由 CardDeepLink 读成 widgetFormId */
  widgetFormId: string = '';
}

/** postCardAction 的 action 对象 */
export class CardAction {
  action: string = 'router';
  bundleName: string = FORM_BUNDLE_NAME;
  moduleName: string = FORM_MODULE_NAME;
  abilityName: string = FORM_ABILITY_NAME;
  params: CardActionParams = new CardActionParams();
}

/**
 * 发起卡片跳转。
 *
 * 用 ArkUI 全局函数 postCardAction(component, action):
 *   /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/component/common.d.ts:1436
 *     declare function postCardAction(component: Object, action: Object): void;
 *   注释: "@param { Object } component - indicate the card entry component."
 *
 * action 对象结构与 FormLinkOptions 一致:
 *   /Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/component/form_link.d.ts
 *     { action: 'router', bundleName, moduleName, abilityName, params }
 *
 * 'router' 由系统直接拉起目标 UIAbility, 不依赖扩展进程是否存活, 这是卡片点击的主路径。
 *
 * @param component 发起点击的卡片组件上下文(在 @Component 里传 this; 传 UIContext 系统不认, 点击无反应)
 */
export function postCardRoute(
  component: Object,
  target: string,
  courseId: number,
  day: number,
  startNode: number
): void {
  try {
    const params = new CardActionParams();
    params.target = target;
    params.courseId = courseId;
    params.day = day;
    params.startNode = startNode;
    const action = new CardAction();
    action.params = params;
    postCardAction(component, action);
  } catch (e) {
    console.error('WidgetCards: postCardRoute failed', e);
  }
}

export function postWidgetConfigureRoute(component: Object): void {
  postCardMessage(component, WIDGET_CONFIGURE);
}

/**
 * 配置按钮跳转 — 直接把实例 formId 放进 want.parameters 拉起编辑页。
 *
 * 必须用 'router' 而不是 'message': 官方文档写明 router 用于「跳转到提供方应用的指定
 * UIAbility」, message 只用于触发 FormExtensionAbility.onFormEvent 刷新卡片内容。
 * 旧实现走 message, 期望在 onFormEvent 里拉起页面, 但扩展进程的 FormExtensionContext
 * 没有 startAbility, 只能借 abilityDelegatorRegistry.getAbilityDelegator() —— 该 API 仅
 * 在测试工具托管下非空, 生产环境必抛 TypeError; 且它写入的 AppStorage 不跨进程,
 * 编辑页读不到 formId。formId 由扩展进程随 FormBindingPayload 下发到卡片。
 *
 * @param formId 本卡片实例 id (来自 @LocalStorageProp('formId'))
 */
export function postWidgetConfigureRouter(component: Object, formId: string): void {
  if (formId === '') {
    // 尚未收到 payload: 退回 message 事件让扩展进程至少刷一次, 不崩。
    postCardMessage(component, WIDGET_CONFIGURE);
    return;
  }
  try {
    const params = new CardActionParams();
    params.target = WIDGET_CONFIGURE;
    params.widgetFormId = formId;
    const action = new CardAction();
    action.params = params;
    postCardAction(component, action);
  } catch (e) {
    console.error('WidgetCards: postWidgetConfigureRouter failed', e);
  }
}

// ═══════════════════════════════════════════════════════════════
// WeekGrid 竖排课名(直书) — 纯逻辑在 utils/VerticalText, 这里做 ArkUI 接线
//
// 对齐 Android WeekGridWidgetProvider v21「竖排直书」:
//   - 课名每字直立纵排(SDK 无 writingStyle 竖排属性 → Column + 逐字 Text)
//   - 拉丁字母组(≥2)整组顺时针旋转 90° 横过来占位
//   - 标点由「竖排标点优化」开关(vert_punct_replace)决定:
//       开 = 替换为 Unicode Vertical Forms(（→︵）《→︽》→︾【→︻】→︼…)后直立 (方案B)
//       关 = 保持原样, 逐个顺时针旋转 90°                             (方案A', Android 默认)
//   - 全表统一字号(每卡算理想字号取全表最小) + 字符级贪心截断 + 省略号
//   - 省略号形态: 开 = ︙ ; 关 = …
// 开关经小组件 payload 的 vertPunct 字段下发(通道对齐 useAlias, 数值 0/1),
// 由 ScheduleWidget 的 updateWeekGrid 写入(与 Android AppPrefs.isVertPunctReplace 同义)。
// 单位约定: 竖排管线一律 vp(字号也用 vp, 对齐 Android px 不随系统字体缩放)。
// ═══════════════════════════════════════════════════════════════

/** WeekGrid 竖排整卡状态 — 全表统一字号 + 每课布局(构建期一次性算好, 按 key 记忆化) */
class VerticalTableState {
  /** 全表统一字号(vp) — 对齐 Android unifiedCharSize */
  unifiedSize: number = 11;
  /** 方案B 开关 — payload vertPunct === 1 */
  useVertForms: boolean = false;
  /** 省略号字符 — 开 = ︙ ; 关 = … */
  ellipsisChar: string = ELLIPSIS_HORIZONTAL;
  /** 每课竖排布局, key = 课程 id */
  layouts: Map<number, VerticalLayout> = new Map<number, VerticalLayout>();
}

/** 竖排管线中间量 — 一门课的 token 化课名与可用高度 */
class CourseVerticalBudget {
  id: number = 0;
  availHeightPx: number = 0;
  tokens: NameToken[] = [];
}

/** 测量回退估算 — MeasureUtils 不可用时按 CJK≈1.0em / ASCII≈0.55em 估宽(vp) */
function estimateTextWidthVp(text: string, fontSizeVp: number): number {
  let w: number = 0;
  const units: string[] = text.split('');
  for (let i = 0; i < units.length; i++) {
    w += units[i].charCodeAt(0) < 128 ? 0.55 : 1.0;
  }
  return w * fontSizeVp;
}

/**
 * ArkUI MeasureUtils → VerticalText.TextMeasurer 适配器。
 * 入参字号 vp; measureText 返回 px, 除以密度换算回 vp。
 * 初始化或测量失败(卡片渲染进程异常)时逐次回退估算, 保证卡片不白屏。
 */
class CardTextMeasurer implements TextMeasurer {
  private mu: MeasureUtils | null = null;
  private density: number = 1;

  /** 传取值函数而不是 UIContext 本身: 卡片渲染进程里取 UIContext 这一步就可能失败 */
  constructor(uiOf: () => UIContext) {
    try {
      const ui: UIContext = uiOf();
      this.mu = ui.getMeasureUtils();
      const d: number = ui.vp2px(1);
      if (d > 0) {
        this.density = d;
      }
    } catch (e) {
      console.error('WidgetCards: CardTextMeasurer init failed', e);
    }
  }

  measureWidthPx(text: string, fontSizePx: number, weight: string = 'bold'): number {
    if (text.length === 0 || fontSizePx <= 0) {
      return 0;
    }
    if (this.mu !== null) {
      try {
        const px: number = this.mu.measureText({
          textContent: text,
          fontSize: `${fontSizePx}vp`,
          fontWeight: weight
        });
        return px / this.density;
      } catch (e) {
        console.error('WidgetCards: measureText failed', e);
      }
    }
    return estimateTextWidthVp(text, fontSizePx);
  }
}

// ═══════════════════════════════════════════════════════
// TodayWidgetCard — 今日课程 (2×2)
// 复刻 WidgetContent.kt: WidgetContent / CourseRow / EmptyTableState / NoCourseState
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
/** 导航按钮参数 — ArkTS 显式 interface (按值 @Builder 不随 barWideFits 刷新) */
interface NavTriangleParams {
  pointLeft: boolean;
  target: string;
  sideMargin: number;
  compact: boolean;
}

interface NavRefreshParams {
  sideMargin: number;
  compact: boolean;
}

@Component
export struct TodayWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  /** 本实例 formId — 由扩展进程随 FormBindingPayload 下发, 配置按钮经 router 拉起编辑页 */
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('date') date: string = '';
  @LocalStorageProp('dayName') dayName: string = '';
  @LocalStorageProp('dateLabel') dateLabel: string = '';
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('coursesJson') coursesJson: string = '[]';
  @LocalStorageProp('todayRowsJson') todayRowsJson: string = '[]';
  @LocalStorageProp('schemeBg') schemeBg: string = '#FDFCFF';
  @LocalStorageProp('schemePrimary') schemePrimary: string = '#6750A4';
  @LocalStorageProp('schemeOnSurface') schemeOnSurface: string = '#1C1B1F';
  @LocalStorageProp('schemeOnSurfaceVariant') schemeOnSurfaceVariant: string = '#79747E';
  @LocalStorageProp('schemePrimaryContainer') schemePrimaryContainer: string = '#EADDFF';
  @LocalStorageProp('schemeOnPrimaryContainer') schemeOnPrimaryContainer: string = '#1C1B1F';
  @LocalStorageProp('schemeSurfaceContainer') schemeSurfaceContainer: string = '#F3EDF7';
  @LocalStorageProp('schemeSurfaceVariant') schemeSurfaceVariant: string = '#E7E0EC';
  /** 小组件显示别名 — 1 = 用别名, 0 = 用原名 (对齐 Android AppPrefs.isWidgetUseAlias) */
  @LocalStorageProp('useAlias') useAlias: number = 0;
  /**
   * 今日卡标题覆盖 — 对齐 Android TodayWidget.kt:495 + WidgetBitmapRenderers.kt:268
   * (weekDisplayStatus = NEAREST_BUSY_DAY 时 statusText「最近有课的一天」顶掉默认标题)。
   * 非空 = 显示 payload 下发的完整标题「最近有课的一天 · 周X」; 空 = 维持「今天 · 周X」。
   * 与 FormBindingPayload.todayTitle 成对出现 (ScheduleWidget.updateToday 写入)。
   */
  @LocalStorageProp('todayTitle') todayTitle: string = '';
  /** 导航态标记 — 1 = 正在看今天 (回今天钮隐藏), 0 = 看其他日期 (Android data.isToday 取反下发) */
  @LocalStorageProp('isToday') isToday: number = 1;
  /** 强制滚动(实验) — 1 = 全列表可滚, 0 = FIXED 固定窗口 (Android forceScroll 同款闸) */
  @LocalStorageProp('scrollEnabled') scrollEnabled: number = 0;
  /** 学期外状态 — 0 在学期内, 1 学期前, 2 学期后 (Android renderTodayRegular 学期外分支) */
  @LocalStorageProp('semesterStatus') semesterStatus: number = 0;
  @LocalStorageProp('showDate') showDate: number = 1;
  /** 内容区实测高 (vp) — FIXED 窗口预算 (Android computeTodayWindow availH 卡面同源) */
  /** 灰显删除线样式 — 1 = 灰显课名画删除线 (对齐 Android getHolidayStyle==strikethrough) */
  @LocalStorageProp('strike') strike: number = 0;
  /** 外观 v110 — 课程小色标 (Android Scheme.courseColorMarker): 1 = 左侧 3vp 色标条, 块底透明 */
  @LocalStorageProp('courseMarker') courseMarker: number = 0;
  /** 外观 v110 — 全透明档 (Android Scheme.minimal): 1 = 米白墨色 + 文字阴影 + 淡分隔线 */
  @LocalStorageProp('minimal') minimal: number = 0;
  /** 外观 v110 — 课程块填充 alpha (Android Scheme.courseFillAlpha): -1 = 不透明整块 */
  @LocalStorageProp('courseFillAlpha') courseFillAlpha: number = -1;
  /** 外观 v110 — 剩余课程胶囊开关 (Android appearance.showRemainingCourseCapsule, 默认 true) */
  @LocalStorageProp('showCapsule') showCapsule: number = 1;
  /** 外观 v110 — 最近有课日目标存在 (Android data.nearestBusyTargetDate != null): 中钮今天⇄最近有课日往返 */
  @LocalStorageProp('hasNearestBusy') hasNearestBusy: number = 0;
  @State listH: number = 0;
  /** 导航钮开关 — WeekGrid 最小档内嵌今日脸时传 0 (Android pushTodayData receiverClass=null) */
  navButtons: number = 1;
  /**
   * 底部条宽档放得下判定 — Android TodayWidget.bottomBarWideFits:
   * pad(10+10) + 胶囊(36) + 间隙(4) + 按钮(今日态 80 / 导航态 132) ≤ wDp;
   * 放不下换紧凑档 (32×24 钮、零间距、条 pad 6), 胶囊两档恒画。
   * 本卡三变体 (4*4 / 2*2 / 2*4) 共用 TodayWidgetForm, 卡宽用实测宽而非 payload。
   */
  @State barW: number = 0;
  private winKey: string = '';
  private winHas: boolean = false;
  private winResult: WindowResult | null = null;

  build() {
    Column() {
      Column() {
        // Title row: 今天 · 周X    M/d — 跳转态标题换成「最近有课的一天 · 周X」, 日期行随 targetDate
        Row() {
          Text(this.todayTitle !== '' ? this.todayTitle : todayDayTitle(this.dayName))
            .fontSize('15fp')
            .fontWeight(FontWeight.Bold)
            .fontColor(this.schemePrimary)
            .layoutWeight(1)
            .shadow(this.minimal === 1
              ? { radius: MINIMAL_SHADOW_RADIUS, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
              : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
          if (this.showDate === 1 && this.isToday === 1 && this.loading !== 1) {
            Text(this.dateLabel)
              .fontSize('12fp')
              .fontColor(this.schemeOnSurfaceVariant)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Column().height('4vp')

        // 内容区容器 — 实测高喂 FIXED 窗口预算 (Android computeTodayWindow availH 卡面同源;
        // 底部导航条在容器外, 满足「条高在预算外恒扣」的填满档前提)
        Column() {
          if (this.loading) {
            this.LoadingState()
          } else if (!this.hasTable) {
            this.EmptyTableState()
          } else if (this.semesterStatus !== 0) {
            this.OutOfSemesterState()
          } else if (!this.coursesJson || this.coursesJson === '[]') {
            this.NoCourseState()
          } else if (this.allDone()) {
            // Android ALL_DONE 公共闸: 无课程行; +0 胶囊即「已结束」标记 (状态行已退场)
            Column().width('100%')
          } else {
            this.CourseList()
          }
        }
        .width('100%')
        .layoutWeight(1)
        .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
          this.listH = newSize.height as number;
        })

        if (this.navButtons === 1 && this.loading !== 1) {
        // 底部日期导航条 — Android configureTodayBar: 前一天三角 / 回今天刷新箭头 / 后一天三角
        // (回今天仅导航态显示; 「+N」胶囊恒画, 宽/紧凑档按 bottomBarWideFits 选档)
        Row() {
          if (this.showCapsule === 1) {
            Text(this.hiddenCount() > 0 ? `+${this.hiddenCount()}` : '+0')
              .fontSize('11fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(this.schemeOnSurfaceVariant)
              .backgroundColor(this.schemeSurfaceVariant)
              .borderRadius('50vp')
              .height('20vp')
              .constraintSize({ minWidth: '30vp' })
              .textAlign(TextAlign.Center)
              .padding({ left: '8vp', right: '8vp', top: '2vp', bottom: '2vp' })
              .shadow(this.minimal === 1
                ? { radius: 1, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
                : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
          }
          Blank()
          this.NavTriangleButton({ pointLeft: true, target: TODAY_NAV_PREV, sideMargin: 0, compact: !this.barWideFits() })
          if (this.isToday === 0 || this.hasNearestBusy === 1) {
            this.NavRefreshButton({ sideMargin: this.barWideFits() ? 6 : 0, compact: !this.barWideFits() })
          }
          this.NavTriangleButton({ pointLeft: false, target: TODAY_NAV_NEXT, sideMargin: this.barWideFits() ? 6 : 0, compact: !this.barWideFits() })
        }
        .width('100%')
        .height('28vp')
        .padding({ left: this.barWideFits() ? '10vp' : '6vp', right: this.barWideFits() ? '10vp' : '6vp' })
        .alignItems(VerticalAlign.Center)
        .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
          this.barW = newSize.width as number;
        })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg)
      .borderRadius('20vp')
      .padding({ left: '10vp', right: '10vp', top: '10vp', bottom: '14vp' })
      // 今日卡片整卡点击 → 今日页
      .onClick(() => {
        postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  /** Android bottomBarWideFits (v110 签名): 20 + 可选胶囊(36+4) + 按钮(无导航 0/中钮 132/否则 80) ≤ 条宽 */
  private barWideFits(): boolean {
    return bottomBarWideFits(this.barW, this.isToday === 1, this.navButtons === 1,
      this.showCapsule === 1, this.isToday === 0 || this.hasNearestBusy === 1);
  }

  /** 三角钮 — Android renderNavTriangle: surfaceVariant 圆角底内缩 4/3、半径 7; 紧凑档 32×24 内缩 2 */
  @Builder NavTriangleButton($$: NavTriangleParams) {
    Column() {
      Column() {
        Image($$.pointLeft ? $r('app.media.ic_nav_prev_day') : $r('app.media.ic_nav_next_day'))
          .width('16vp')
          .height('16vp')
          .fillColor(this.schemeOnSurfaceVariant)
      }
      .width($$.compact ? '28vp' : NAV_BUTTON_INNER_W)
      .height($$.compact ? '20vp' : NAV_BUTTON_INNER_H)
      .backgroundColor(this.schemeSurfaceVariant)
      .borderRadius('7vp')
      .alignItems(HorizontalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .shadow(this.minimal === 1
        ? { radius: 1, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
        : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
    }
    .width($$.compact ? '32vp' : NAV_BUTTON_W)
    .height($$.compact ? '24vp' : NAV_BUTTON_H)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .margin({
      left: $$.pointLeft ? `${$$.sideMargin}vp` : '0vp',
      right: $$.pointLeft ? '0vp' : `${$$.sideMargin}vp`
    })
    .onClick(() => {
      postCardMessage(this, $$.target);
    })
  }

  /** 回今天钮 — Android renderNavRefresh: 270° 弧 2vp 圆头描边 + 实心箭头尖 (旧实现整弧误填充) */
  @Builder NavRefreshButton($$: NavRefreshParams) {
    Column() {
      Column() {
        Image($r('app.media.ic_nav_back_today'))
          .width('16vp')
          .height('16vp')
          .fillColor(this.schemeOnSurfaceVariant)
      }
      .width($$.compact ? '28vp' : NAV_BUTTON_INNER_W)
      .height($$.compact ? '20vp' : NAV_BUTTON_INNER_H)
      .backgroundColor(this.schemeSurfaceVariant)
      .borderRadius('7vp')
      .alignItems(HorizontalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .shadow(this.minimal === 1
        ? { radius: 1, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
        : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
    }
    .width($$.compact ? '32vp' : NAV_BUTTON_W)
    .height($$.compact ? '24vp' : NAV_BUTTON_H)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .margin({ left: `${$$.sideMargin}vp`, right: `${$$.sideMargin}vp` })
    .onClick(() => {
      postCardMessage(this, TODAY_NAV_RESET);
    })
  }

  @Builder EmptyTableState() {
    Column() {
      Text($r('app.string.widget_create_schedule'))
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder NoCourseState() {
    Column() {
      Text($r('app.string.today_no_course'))
        .fontSize('16fp')
        .fontWeight(FontWeight.Bold)
        .fontColor(this.schemeOnSurface)
      Column().height('4vp')
      Text($r('app.string.today_rest'))
        .fontSize('12fp')
        .fontColor(this.schemeOnSurfaceVariant)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder OutOfSemesterState() {
    Column() {
      Text(this.semesterStatus === 1 ? $r('app.string.semester_not_started') : $r('app.string.semester_ended'))
        .fontSize('15fp')
        .fontWeight(FontWeight.Bold)
        .fontColor(this.schemeOnSurface)
      Column().height('7vp')
      Text($r('app.string.today_semester_out_hint'))
        .fontSize('11fp')
        .fontColor(this.schemeOnSurfaceVariant)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder CourseList() {
    List() {
      if (this.listH > 0) {
      ForEach(this.windowedRows(), (row: TodayLaneRow) => {
        ListItem() {
          this.CourseLaneRow(row)
        }
        .margin({ bottom: '4vp' })
      }, (row: TodayLaneRow) => `today-${JSON.stringify(row)}`)

      }
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  @Builder CourseRow(course: CourseCardData) {
    Stack({ alignContent: Alignment.Start }) {
      Row() {
        Column() {
          Text(displayNameOf(course.courseName, course.alias, this.useAlias === 1))
            .fontSize(this.rowNameFontVp())
            .fontWeight(FontWeight.Bold)
            .fontColor(this.courseTextColor(course.bgColor))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .decoration({ type: (course.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
            .shadow(this.minimal === 1
              ? { radius: MINIMAL_SHADOW_RADIUS, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
              : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
          Column().height('2vp')
          Text(course.metaText)
            .fontSize(`${this.rowNameFontNum() - 2}fp`)
            .fontColor(this.courseTextColor(course.bgColor))
            .decoration({ type: (course.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .shadow(this.minimal === 1
              ? { radius: MINIMAL_SHADOW_RADIUS, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
              : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .padding({ left: this.courseMarker === 1 ? '8vp' : '3vp', right: '3vp' })
      .alignItems(VerticalAlign.Center)
      // 灰课文字 alpha — Android drawCourse 文字恒 applyAlpha(textColor, greyAlpha);
      // marker/fillAlpha 档填充 alpha 已单独处理, 文字仍需叠灰
      .opacity(course.grey === 1 && (this.courseMarker === 1 || this.courseFillAlpha >= 0) ? 0.6 : 1)
      if (this.courseMarker === 1) {
        // 课程小色标 — Android drawCourse marker 分支: 3dp 宽, min(h*0.65, 20dp) 高, 垂直居中
        Column()
          .width('3vp')
          .height(`${markerHeightVp(TODAY_ROW_H_VP)}vp`)
          .backgroundColor(course.bgColor)
          .borderRadius('1vp')
          .opacity(course.grey === 1 ? 0.6 : 1)
      }
    }
    .width('100%')
    .height(`${TODAY_ROW_H_VP}vp`)
    .backgroundColor(courseBlockBg(course.bgColor, this.courseMarker === 1,
      fillAlphaFromPayload(this.courseFillAlpha), course.grey === 1))
    .opacity(course.grey === 1 && this.courseMarker === 0 && this.courseFillAlpha < 0 ? 0.6 : 1)
    .borderRadius('8vp')
    // 单个课程块点击 → 课表页(带课程定位参数)
    .onClick(() => {
      postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
    })
  }

  @Builder CourseLaneRow(row: TodayLaneRow) {
    Row({ space: '5vp' }) {
      ForEach(this.laneIndexes(row.laneCount), (lane: number) => {
        Row() {
          // 栏间浅细竖线 — Android renderTodayRegular:534-547 sepColor=(onSurface RGB)|(minimal?0x26:0x4D)
          if (lane > 0) {
            Divider()
              .vertical(true)
              .strokeWidth(1)
              .height(`${this.laneRowHeightVp(row)}vp`)
              .color(separatorHex(this.schemeOnSurface, this.minimal === 1))
              .margin({ right: '2vp' })
          }
          Column({ space: '3vp' }) {
            ForEach(this.laneCourses(row, lane), (course: CourseCardData) => {
              this.CourseRow(course)
            }, (course: CourseCardData) => `today-${JSON.stringify(course)}`)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Top)
      }, (lane: number) => `today-lane-${row.key}-${lane}`)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  /** 冲突行总高 — Android laneRowTotalH = maxStack*rowH + (maxStack-1)*stackGap */
  private laneRowHeightVp(row: TodayLaneRow): number {
    let maxStack: number = 1;
    for (let lane = 0; lane < row.laneCount; lane++) {
      maxStack = Math.max(maxStack, this.laneCourses(row, lane).length);
    }
    return maxStack * TODAY_ROW_H_VP + (maxStack - 1) * 3;
  }

  /** 课程名字号 — Android renderTodayRegular:528/553: 单课行 13sp, 冲突栏内 10sp (meta = name - 2);
   * 只看窗内行 (渲染器只画 visibleCourses 的行) */
  private rowNameFontNum(): number {
    for (const row of this.windowedRows()) {
      if (row.laneCount > 1) { return 10; }
    }
    return 13;
  }

  private rowNameFontVp(): string {
    return `${this.rowNameFontNum()}fp`;
  }

  /** 课程块文字色 — 按底色亮度自适应 (对齐 Android CourseColorUtil.textColorOn) */
  private courseTextColor(bg: string): string {
    return courseTextColorFor(bg, this.courseMarker === 1, this.minimal === 1,
      this.isDark === 1, this.schemeOnSurface);
  }

  // ═══ FIXED 窗口 (Android computeTodayWindow 卡面侧对应物) ═══

  /** 窗口结果 — 按 (payload, 实测高, 分钟, 导航态) 记忆化; 同分钟内重复调用零成本 */
  private todayWindow(): WindowResult {
    const now = new Date();
    const nowMin: number = now.getHours() * 60 + now.getMinutes();
    const key: string = `${this.coursesJson}|${this.todayRowsJson}|${this.listH}|${this.scrollEnabled}|${this.isToday}|${this.semesterStatus}|${nowMin}`;
    if (this.winHas && this.winKey === key && this.winResult !== null) {
      return this.winResult;
    }
    const parsed: CourseCardData[] = this.parseCourses();
    const entries: WindowEntry[] = [];
    for (const row of this.parseTodayRows(parsed)) {
      const entry = new WindowEntry();
      let stackCount: number = 1;
      for (let lane = 0; lane < row.laneCount; lane++) {
        stackCount = Math.max(stackCount, this.laneCourses(row, lane).length);
      }
      entry.ids = row.courses.map((course: CourseCardData): number => course.id);
      entry.heightVp = stackCount * TODAY_ROW_H_VP + (stackCount - 1) * 3;
      let startMin: number = -1;
      let endMin: number = -1;
      for (const course of row.courses) {
        const range = parseClockRange(course.winTime !== '' ? course.winTime : course.timeStr);
        if (range !== null) {
          if (startMin < 0 || range[0] < startMin) { startMin = range[0]; }
          if (endMin < 0 || range[1] > endMin) { endMin = range[1]; }
        }
      }
      entry.startMin = startMin;
      entry.endMin = endMin;
      entries.push(entry);
    }
    const r = new WindowResult();
    if (this.scrollEnabled === 1 || this.hasTable !== 1 || this.semesterStatus !== 0 || entries.length === 0) {
      // 滚动实验开关开 / 无表 / 学期外 / 无课 → 不裁窗: 全量行 + 计数 0
      // (Android TodayWidget.kt:281-286 win=null 同档)
      r.visible = entries;
      this.winKey = key; this.winHas = true; this.winResult = r;
      return r;
    }
    const result = fixedWindow(entries, this.listH,
      this.isToday === 1 ? WindowMode.TIME_WINDOW : WindowMode.HEAD,
      nowMin, TODAY_ROW_GAP_VP, 0);
    this.winKey = key; this.winHas = true; this.winResult = result;
    return result;
  }


  /** 窗内课程 — 行序展开 ids 后按 parseCourses 保序过滤 */
  private windowedRows(): TodayLaneRow[] {
    const win = this.todayWindow();
    const out: TodayLaneRow[] = [];
    for (const row of win.visible) {
      const found = this.parseTodayRows(this.parseCourses()).find((candidate: TodayLaneRow): boolean =>
        candidate.key === row.ids.join('-'));
      if (found !== undefined) { out.push(found); }
    }
    return out;
  }

  private parseTodayRows(all: CourseCardData[]): TodayLaneRow[] {
    let serialized: TwoDayRowJson[] = [];
    try { serialized = JSON.parse(this.todayRowsJson) as TwoDayRowJson[]; } catch (_) { serialized = []; }
    const out: TodayLaneRow[] = [];
    for (const row of serialized) {
      const item = new TodayLaneRow();
      item.key = row.ids.join('-');
      item.laneCount = Math.max(row.laneCount, 1);
      for (let index = 0; index < row.ids.length; index++) {
        const course = all.find((candidate: CourseCardData): boolean => candidate.id === row.ids[index]);
        if (course !== undefined) {
          item.courses.push(course);
          item.lanes.push(row.laneCount > 1 ? (row.lanes[index] ?? 0) : 0);
        }
      }
      if (item.courses.length > 0) { out.push(item); }
    }
    if (out.length > 0 || serialized.length > 0) { return out; }
    for (const course of all) {
      const item = new TodayLaneRow();
      item.key = `${course.id}`;
      item.courses = [course];
      item.lanes = [0];
      out.push(item);
    }
    return out;
  }

  private laneIndexes(count: number): number[] {
    const out: number[] = [];
    for (let index = 0; index < count; index++) { out.push(index); }
    return out;
  }

  private laneCourses(row: TodayLaneRow, lane: number): CourseCardData[] {
    const out: CourseCardData[] = [];
    for (let index = 0; index < row.courses.length; index++) {
      if (row.lanes[index] === lane) { out.push(row.courses[index]); }
    }
    return out;
  }

  /** 「+N」胶囊计数 — 窗尾之后隐藏课程数 (Android hiddenAheadCourses) */
  private hiddenCount(): number {
    return this.todayWindow().hiddenAheadCourses;
  }

  /** 全部课程已结束 (Android ALL_DONE 公共闸) — 仅固定窗口档可能出现 */
  private allDone(): boolean {
    return this.todayWindow().status === WindowStatus.ALL_DONE;
  }
  private parseCourses(): CourseCardData[] {
    try {
      const arr: CourseCardJson[] = JSON.parse(this.coursesJson) as CourseCardJson[];
      return arr.map((c: CourseCardJson): CourseCardData => ({
        id: c.id,
        courseName: c.courseName,
        alias: c.alias,
        timeStr: c.timeStr,
        winTime: c.winTime ?? '',
        bgColor: c.bgColor,
        metaText: this.buildMeta(c),
        day: c.day,
        startNode: c.startNode,
        grey: c.grey ?? 0,
      }));
    } catch (e) {
      console.error('WidgetCards: TodayCard parseCourses failed', e);
      return [];
    }
  }

  private buildMeta(c: CourseCardJson): string {
    const timeStr = c.timeStr;
    const room = c.room;
    return timeStr + (room ? ` · ${room}` : '');
  }
}

// ═══════════════════════════════════════════════════════
// WeekListWidgetCard — 7列日列 (4×4)
// 复刻 WidgetContent.kt: WeekListContent
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct WeekListWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  /** 本实例 formId — 由扩展进程随 FormBindingPayload 下发, 配置按钮经 router 拉起编辑页 */
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';
  /** 小组件显示别名 — 1 = 用别名, 0 = 用原名 (对齐 Android AppPrefs.isWidgetUseAlias) */
  @LocalStorageProp('useAlias') useAlias: number = 0;
  /** 课程名之间是否画分隔线 — 对齐 Android AppPrefs.isWidgetSeparator */
  @LocalStorageProp('showSeparator') showSeparator: number = 0;
  /** 列课程区实测高 (vp) — FIXED 窗口预算 (Android availH = hDp - 58 - statusH 同源) */
  @State colH: number = 0;
  /** 窗口记忆化 — 键 = 星期|payload|实测高|滚动开关 */
  private winMemo: Map<string, WindowResult> = new Map();
  /** 强制滚动 — payload.scrollEnabled (合并接线: List 滚动闸) */
  @LocalStorageProp('scrollEnabled') scrollEnabled: number = 0;
  /** 学期外状态 — 0 在学期内, 1 学期前, 2 学期后 (Android WeekData.semesterStatus 同源) */
  @LocalStorageProp('semesterStatus') semesterStatus: number = 0;
  /** 灰显删除线样式 (Android getHolidayStyle==strikethrough) */
  @LocalStorageProp('strike') strike: number = 0;
  /** 「·小」档双脸 — compact 窗口列 JSON (Android compactShownDays 同源, provider 侧下发) */
  @LocalStorageProp('compactDaysJson') compactDaysJson: string = '';
  /** 档位标记 — 1 = 「·小」变体 (Android WidgetVariant.SMALL), 0 = 全量档 */
  @LocalStorageProp('smallVariant') smallVariant: number = 0;
  /** 卡片实测宽 (vp) — 150vp 升档闸读它 (Android renderWeekList 的 wDp < 150f) */
  @State cardW: number = 0;

  build() {
    Column() {
      Column() {
        if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable || this.faceDays().length === 0) {
          this.EmptyTableState()
        } else {
          if (this.semesterStatus !== 0) {
            Text(this.semesterStatus === 1 ? $r('app.string.semester_not_started') : $r('app.string.semester_ended'))
              .fontSize('10fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(this.schemeOnSurfaceVariant())
              .width('100%')
              .textAlign(TextAlign.Center)
          }
          this.WeekColumns()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg())
      .borderRadius('20vp')
      .padding({ left: '4vp', right: '4vp', top: '6vp', bottom: '6vp' })
      // 实测卡宽 — 「·小」档 150vp 升档闸 (Android computeSizeDp 的 wDp 对应物)
      .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
        this.cardW = newSize.width as number;
      })
      // 周列表卡片整卡点击 → 课表页
      .onClick(() => {
        postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder EmptyTableState() {
    Column() {
      Text($r('app.string.widget_create_schedule'))
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder WeekColumns() {
    Row() {
      ForEach(this.faceDays(), (day: WeekListDayItem) => {
        Column() {
          // Weekday label
          Text(day.dayLabel)
            .fontSize('12fp')
            .fontWeight(FontWeight.Bold)
            .fontColor(day.isToday ? this.schemeOnPrimaryContainer() : this.schemeOnSurface())
            .opacity(day.grey ? 0.6 : 1)
          Column().height('6vp')

          if (day.courseCount > 0) {
            // Count chip
            Text(day.countText !== '' ? day.countText : courseCountText(day.courseCount))
              .fontSize('9fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(this.schemeOnSurfaceVariant())
              .backgroundColor(this.schemeSurfaceVariant())
              .borderRadius('50vp')
              .padding({ left: '6vp', right: '6vp', top: '2vp', bottom: '2vp' })
              .opacity(day.grey ? 0.6 : 1)
            Column().height('4vp')

            // Course names — List 容器 (scrollEnabled 开才可滚, 关 = FIXED 固定窗口)。
            // 用 List 不用 Scroll: Scroll 没有卡片支持标注, 卡面上整块不显示。
            // 固定窗口档内容按实测高裁过, 不会超出, 无需关闭滚动。
            List() {
              if (this.colH > 0) {
              ForEach(this.wlCourses(day), (course: WeekListCourseItem, idx: number) => {
              ListItem() {
              Column() {
                // 彩色胶囊 — Android renderWeekListRegular:1003-1040: 胶囊不走 drawCourse,
                // bg=pickCourseColor+applyAlpha(day.isGrey?153:255), 文字=textColorOn(bg, s.isDark, onSurface) 同 alpha;
                // 无 marker/fillAlpha/minimal 阴影分支 (WeekList 渲染器不消费这三标记)
                Column() {
                  Text(displayNameOf(course.courseName, course.alias, this.useAlias === 1))
                    .fontSize('9fp')
                    .fontColor(withAlpha(textColorOnHex(course.bgColor, this.schemeIsDark(), this.schemeOnSurface()),
                      course.grey === 1 ? 153 / 255 : 1))
                    .decoration({ type: (course.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                .height('16vp')
                .backgroundColor(withAlpha(course.bgColor, course.grey === 1 ? 153 / 255 : 1))
                .borderRadius('4vp')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Start)
                .margin({ left: '1vp', right: '1vp' })
                .padding({ left: '2vp', right: '2vp' })
                if (idx < day.courses.length - 1) {
                  Column().height('3vp')
                }
              }
              // 单个课程块点击 → 课表页(带课程定位参数)
              .onClick(() => {
                postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
              })
              }
              .width('100%')
              }, (course: WeekListCourseItem, idx: number) => `wlc-${JSON.stringify(course)}|${idx}`)
              }
            }
            .width('100%')
            .layoutWeight(1)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.None)
            .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
              this.colH = newSize.height as number;
            })
            // 「+N」页脚 — 页脚档 best-effort: 有隐藏才画 (Android footerByCol 仅 footer=true)
            if (this.wlFooter(day)) {
              Text(this.wlFooterText(day))
                .fontWeight(FontWeight.Bold)
                .fontSize('9fp')
                .fontColor(this.schemeOnSurfaceVariant())
                .margin({ top: '2vp' })
            }
          }
        }
        .layoutWeight(1)
        .height('100%')
        .padding({ left: '2vp', right: '2vp', top: '6vp', bottom: '6vp' })
        .margin({ left: '2vp', right: '2vp' })
        .backgroundColor(day.isToday ? this.schemePrimaryContainer() : this.schemeSurfaceContainer())
        .borderRadius('14vp')
        .alignItems(HorizontalAlign.Center)
      }, (day: WeekListDayItem) => `wld-${JSON.stringify(day)}`)
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(VerticalAlign.Top)
  }

  // ═══ FIXED 窗口 (Android computeWeekListWindows 卡面侧对应物) ═══

  /** 每列 HEAD 窗口 — 平铺行 16vp 折叠 3vp 间隔, 页脚档 footerH 16vp (Android 19dp 同构) */
  private wlWindow(day: WeekListDayItem): WindowResult {
    const key: string = day.dayOfWeek + '|' + this.faceJson() + '|' + this.colH + '|' + this.scrollEnabled + '|' + this.cardW;
    const hit = this.winMemo.get(key);
    if (hit !== undefined) {
      return hit;
    }
    const inputs: WinCourseInput[] = [];
    for (const c of day.courses) {
      const w = new WinCourseInput();
      w.id = c.id;
      w.timeStr = '';
      inputs.push(w);
    }
    const entries = entriesOfCourses(inputs, WEEKLIST_ROW_VP);
    const r = new WindowResult();
    // compact 脸不叠窗口 — Android WeekListWidget.kt:66 wins 条件 !compactFace
    if (this.scrollEnabled === 1 || this.hasTable !== 1 || entries.length === 0 || this.compactFace()) {
      r.visible = entries;
      this.winMemo.set(key, r);
      return r;
    }
    const result = fixedWindow(entries, this.colH, WindowMode.HEAD, -1, 0, WEEKLIST_FOOTER_VP);
    this.winMemo.set(key, result);
    return result;
  }

  /** 窗内课程 — 窗外课程不渲染 (Android visibleByCol) */
  private wlCourses(day: WeekListDayItem): WeekListCourseItem[] {
    const win = this.wlWindow(day);
    const keep: Map<number, WeekListCourseItem> = new Map();
    for (const c of day.courses) {
      keep.set(c.id, c);
    }
    const out: WeekListCourseItem[] = [];
    for (const row of win.visible) {
      for (const id of row.ids) {
        const found = keep.get(id);
        if (found !== undefined) {
          out.push(found);
        }
      }
    }
    return out;
  }

  /** 页脚档 — 仅 footer=true (有隐藏) 画 (Android footerByCol 仅 footer=true) */
  private wlFooter(day: WeekListDayItem): boolean {
    if (this.scrollEnabled === 1 || this.hasTable !== 1 || this.colH === 0 || this.compactFace()) {
      return false;
    }
    return this.wlWindow(day).footer;
  }
  private wlFooterText(day: WeekListDayItem): string {
    return '+' + this.wlWindow(day).hiddenAheadCourses;
  }

  /** compact 脸判定 — 逐条移植 Android renderWeekList 的 variant==SMALL && wDp < 150f 升档闸 */
  private compactFace(): boolean {
    return this.smallVariant === 1 && this.cardW > 0 && this.cardW < 150
      && this.compactDaysJson.length > 0;
  }

  /** 当前脸的列集 JSON — 解析与窗口记忆化键共用单一口径 */
  private faceJson(): string {
    return this.compactFace() ? this.compactDaysJson : this.daysJson;
  }

  /** 当前脸列集 — 窄卡走 compact 三天窗口, 拖大 ≥150vp 自动升档回全量排版 */
  private faceDays(): WeekListDayItem[] {
    return this.parseFrom(this.faceJson());
  }

  private parseDays(): WeekListDayItem[] {
    return this.parseFrom(this.daysJson);
  }

  private parseFrom(json: string): WeekListDayItem[] {
    try {
      const arr: WeekListDayJson[] = JSON.parse(json) as WeekListDayJson[];
      return arr.map((d: WeekListDayJson): WeekListDayItem => ({
        dayOfWeek: d.dayOfWeek,
        dayLabel: d.dayLabel,
        isToday: d.isToday === 1,
        courseCount: d.courseCount,
        countText: d.countText ?? '',
        courses: JSON.parse(d.coursesJson || '[]') as WeekListCourseItem[],
        grey: d.grey === 1,
      }));
    } catch (e) {
      console.error('WidgetCards: WeekListCard parseDays failed', e);
      return [];
    }
  }

  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { console.error('WidgetCards: parseScheme failed', e); return {}; }
  }

  /** 胶囊文字色判定用 scheme.isDark — Android renderWeekListRegular textColorOn(bg, s.isDark, onSurface);
   * 自定义深/浅底色会翻转 scheme.isDark (resolveTodayScheme), payload isDark 不随之翻转 */
  private schemeIsDark(): boolean {
    const raw: Object | undefined = this.parseScheme()['isDark'] as Object | undefined;
    if (raw === true) { return true; }
    if (raw === false) { return false; }
    return this.isDark === 1;
  }

  private schemeBg(): string { return this.parseScheme()['bg'] || '#FDFCFF'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
  private schemePrimaryContainer(): string { return this.parseScheme()['primaryContainer'] || '#EADDFF'; }
  private schemeOnPrimaryContainer(): string { return this.parseScheme()['onPrimaryContainer'] || '#1C1B1F'; }
  private schemeSurfaceContainer(): string { return this.parseScheme()['surfaceContainer'] || '#F3EDF7'; }
  private schemeSurfaceVariant(): string { return this.parseScheme()['surfaceVariant'] || '#E7E0EC'; }
}

// ═══════════════════════════════════════════════════════
// WeekViewWidgetCard — 本周课表 (纯主题色文字版)
// 复刻 Android renderWeekViewRegular: 布局与 WeekList 同构 (7 列竖排),
// 课程名无彩色胶囊 — 纯文字 (today 0.82 alpha onPrimaryContainer / 其余 onSurfaceVariant),
// maxLines 2 + 可选分隔线 + 列底粗体「+N」; 学期外全宽状态行; 逐列 HEAD 窗口
// (行数×行高+3dp 尾距, footerH = lineH+3; Android computeWeekViewWindows 同构)。
// ═══════════════════════════════════════════════════════

const WEEKVIEW_LINE_H_VP: number = 11;
const WEEKVIEW_FOOTER_VP: number = 14;

// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct WeekViewWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  /** 本实例 formId — 由扩展进程随 FormBindingPayload 下发, 配置按钮经 router 拉起编辑页 */
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';
  /** 小组件显示别名 — 1 = 用别名, 0 = 用原名 (对齐 Android AppPrefs.isWidgetUseAlias) */
  @LocalStorageProp('useAlias') useAlias: number = 0;
  /** 课程名之间是否画分隔线 — WeekView 中为活开关 (Android renderWeekViewRegular 实际使用) */
  @LocalStorageProp('showSeparator') showSeparator: number = 0;
  /** 学期外状态 — 0 在学期内, 1 学期前, 2 学期后 (Android WeekData.semesterStatus 同源) */
  @LocalStorageProp('semesterStatus') semesterStatus: number = 0;
  /** 列课程区实测高 (vp) — FIXED 窗口预算 (Android availH = hDp - 56 - statusH 同源) */
  @State colH: number = 0;
  /** 列实测宽 (vp) — 课程名折行预算 maxTextWidth = colW - 8 (textPad 4dp×2 同源) */
  @State colW: number = 0;
  /** 窗口记忆化 — 键 = 星期|payload|实测高|实测宽|滚动开关 */
  private winMemo: Map<string, WindowResult> = new Map();
  /** 强制滚动 — payload.scrollEnabled (合并接线: Scroll 滚动闸) */
  @LocalStorageProp('scrollEnabled') scrollEnabled: number = 0;
  /** 「·小」档双脸 — compact 窗口列 JSON (Android compactShownDays 同源, provider 侧下发) */
  @LocalStorageProp('compactDaysJson') compactDaysJson: string = '';
  /** 档位标记 — 1 = 「·小」变体 (Android WidgetVariant.SMALL), 0 = 全量档 */
  @LocalStorageProp('smallVariant') smallVariant: number = 0;
  /** 卡片实测宽 (vp) — 150vp 升档闸读它 (Android renderWeekView 的 wDp < 150f) */
  @State cardW: number = 0;

  build() {
    Column() {
      Column() {
        if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable || this.faceDays().length === 0) {
          this.EmptyTableState()
        } else {
          if (this.semesterStatus !== 0) {
            Text(this.semesterStatus === 1 ? $r('app.string.semester_not_started') : $r('app.string.semester_ended'))
              .fontSize('10fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(this.schemeOnSurfaceVariant())
              .width('100%')
              .textAlign(TextAlign.Center)
          }
          this.WeekColumns()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg())
      .borderRadius('20vp')
      .padding({ left: '4vp', right: '4vp', top: '6vp', bottom: '6vp' })
      // 实测卡宽 — 「·小」档 150vp 升档闸 (Android computeSizeDp 的 wDp 对应物)
      .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
        this.cardW = newSize.width as number;
      })
      // 周视图卡片整卡点击 → 今日页 (Android WidgetRoutes.tapIntent 统一目标)
      .onClick(() => {
        postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder EmptyTableState() {
    Column() {
      Text($r('app.string.widget_create_schedule'))
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder WeekColumns() {
    Row() {
      ForEach(this.faceDays(), (day: WeekListDayItem) => {
        Column() {
          // Weekday label
          Text(day.dayLabel)
            .fontSize('12fp')
            .fontWeight(FontWeight.Bold)
            .fontColor(day.isToday ? this.schemeOnPrimaryContainer() : this.schemeOnSurface())
            .opacity(day.grey ? 153 / 255 : 1)
          Column().height('6vp')

          if (day.courseCount > 0) {
            // Count chip
            Text(day.countText !== '' ? day.countText : courseCountText(day.courseCount))
              .fontSize('9fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(this.schemeOnSurfaceVariant())
              .backgroundColor(this.schemeSurfaceVariant())
              .borderRadius('50vp')
              .padding({ left: '6vp', right: '6vp', top: '2vp', bottom: '2vp' })
              .opacity(day.grey ? 153 / 255 : 1)
            Column().height('4vp')

            // Course names — List 容器 (scrollEnabled 开才可滚, 关 = FIXED 固定窗口)
            List() {
              if (this.colH > 0 && this.colW > 0) {
              ForEach(this.wvCourses(day), (course: WeekListCourseItem, idx: number) => {
              ListItem() {
              Column() {
                // 纯文字课名 — today 0.82 alpha onPrimaryContainer / 其余 onSurfaceVariant
                // (Android renderWeekViewRegular: 0xD1 alpha onPrimaryContainer)
                Text(displayNameOf(course.courseName, course.alias, this.useAlias === 1))
                  .fontSize('9fp')
                  .fontColor(day.isToday ? this.todayTextColor() : this.schemeOnSurfaceVariant())
                  .maxLines(2)
                  .width('100%')
                  .textAlign(TextAlign.Start)
                  .padding({ left: '2vp', right: '2vp' })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                // 课程间分隔: 开关 ON → 1vp@40% 线; OFF → 纯 3dp 留白 (Android 同源)
                if (idx < this.wvCourses(day).length - 1) {
                  if (this.showSeparator === 1) {
                    Column().height('1.5vp')
                    Divider()
                      .width('100%')
                      .height('1vp')
                      .color(this.vlineColor())
                    Column().height('1.5vp')
                  } else {
                    Column().height('3vp')
                  }
                }
              }
              // 单个课程块点击 → 课表页(带课程定位参数)
              .onClick(() => {
                postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
              })
              }
              .width('100%')
              }, (course: WeekListCourseItem, idx: number) => `wvc-${JSON.stringify(course)}|${idx}`)
              }
            }
            .width('100%')
            .layoutWeight(1)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.None)
            .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
              this.colH = newSize.height as number;
              this.colW = newSize.width as number;
            })
            // 「+N」页脚 — 页脚档 best-effort: 有隐藏才画 (Android footerByCol 仅 footer=true)
            if (this.wvFooter(day)) {
              Text(this.wvFooterText(day))
                .fontSize('9fp')
                .fontWeight(FontWeight.Bold)
                .fontColor(this.schemeOnSurfaceVariant())
                .margin({ top: '2vp' })
            }
          }
        }
        .layoutWeight(1)
        .height('100%')
        .padding({ left: '2vp', right: '2vp', top: '6vp', bottom: '6vp' })
        .margin({ left: '2vp', right: '2vp' })
        .backgroundColor(day.isToday ? this.schemePrimaryContainer() : this.schemeSurfaceContainer())
        .borderRadius('14vp')
        .alignItems(HorizontalAlign.Center)
      }, (day: WeekListDayItem) => `wvd-${JSON.stringify(day)}`)
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(VerticalAlign.Top)
  }

  // ═══ FIXED 窗口 (Android computeWeekViewWindows 卡面侧对应物) ═══

  /** 课程名折行数 — wrapMax2Lines 对应物: 宽度超列宽按 2 行计 (Android 行数×lineH+3 同源) */
  private estLines(name: string): number {
    if (this.colW <= 8) {
      return 1;
    }
    const m = new CardTextMeasurer((): UIContext => this.getUIContext());
    const w: number = m.measureWidthPx(name, 9, 'normal');
    const maxW: number = this.colW - 8;
    return w > maxW ? 2 : 1;
  }

  /** 每列 HEAD 窗口 — 逐课行高 = 行数×lineH + 3dp 尾距, 页脚档 lineH+3 */
  private wvWindow(day: WeekListDayItem): WindowResult {
    const key: string = day.dayOfWeek + '|' + this.faceJson() + '|' + this.colH + '|' + this.colW + '|' + this.scrollEnabled + '|' + this.showSeparator + '|' + this.cardW;
    const hit = this.winMemo.get(key);
    if (hit !== undefined) {
      return hit;
    }
    const entries: WindowEntry[] = [];
    for (const c of day.courses) {
      const e = new WindowEntry();
      e.ids = [c.id];
      e.heightVp = this.estLines(displayNameOf(c.courseName, c.alias, this.useAlias === 1)) * WEEKVIEW_LINE_H_VP + (this.showSeparator === 1 ? 4 : 3);
      entries.push(e);
    }
    const r = new WindowResult();
    // compact 脸不叠窗口，改按 Android maxCoursesPerDay=5 封顶
    // (renderWeekViewCompact → renderWeekViewRegular 收到 visibleByCol=null → courses.take(5))
    if (this.compactFace()) {
      r.visible = entries.slice(0, 5);
      this.winMemo.set(key, r);
      return r;
    }
    if (this.scrollEnabled === 1 || this.hasTable !== 1 || entries.length === 0) {
      r.visible = entries;
      this.winMemo.set(key, r);
      return r;
    }
    const result = fixedWindow(entries, this.colH, WindowMode.HEAD, -1, 0, WEEKVIEW_FOOTER_VP);
    this.winMemo.set(key, result);
    return result;
  }

  /** 窗内课程 — 窗外课程不渲染 (Android visibleByCol) */
  private wvCourses(day: WeekListDayItem): WeekListCourseItem[] {
    const win = this.wvWindow(day);
    const keep: Map<number, WeekListCourseItem> = new Map();
    for (const c of day.courses) {
      keep.set(c.id, c);
    }
    const out: WeekListCourseItem[] = [];
    for (const row of win.visible) {
      for (const id of row.ids) {
        const found = keep.get(id);
        if (found !== undefined) {
          out.push(found);
        }
      }
    }
    return out;
  }

  /** 页脚档 — 仅 footer=true (有隐藏) 画 (Android footerByCol 仅 footer=true) */
  private wvFooter(day: WeekListDayItem): boolean {
    if (this.scrollEnabled === 1 || this.hasTable !== 1 || this.colH === 0 || this.compactFace()) {
      return false;
    }
    return this.wvWindow(day).footer;
  }

  private wvFooterText(day: WeekListDayItem): string {
    return '+' + this.wvWindow(day).hiddenAheadCourses;
  }

  /** today 课名颜色 — onPrimaryContainer 叠 0.82 alpha (Android 0xD1 同源) */
  private todayTextColor(): string {
    return withAlphaPrefix('D1', this.schemeOnPrimaryContainer());
  }

  /** 分隔线颜色 — onSurfaceVariant 叠 40% alpha (Android 0x66000000 同源) */
  private vlineColor(): string {
    return withAlphaPrefix('66', this.schemeOnSurfaceVariant());
  }

  /** compact 脸判定 — 逐条移植 Android renderWeekView 的 variant==SMALL && wDp < 150f 升档闸 */
  private compactFace(): boolean {
    return this.smallVariant === 1 && this.cardW > 0 && this.cardW < 150
      && this.compactDaysJson.length > 0;
  }

  /** 当前脸的列集 JSON — 解析与窗口记忆化键共用单一口径 */
  private faceJson(): string {
    return this.compactFace() ? this.compactDaysJson : this.daysJson;
  }

  /** 当前脸列集 — 窄卡走 compact 三天窗口, 拖大 ≥150vp 自动升档回全量排版 */
  private faceDays(): WeekListDayItem[] {
    return this.parseFrom(this.faceJson());
  }

  private parseDays(): WeekListDayItem[] {
    return this.parseFrom(this.daysJson);
  }

  private parseFrom(json: string): WeekListDayItem[] {
    try {
      const arr: WeekListDayJson[] = JSON.parse(json) as WeekListDayJson[];
      return arr.map((d: WeekListDayJson): WeekListDayItem => ({
        dayOfWeek: d.dayOfWeek,
        dayLabel: d.dayLabel,
        isToday: d.isToday === 1,
        courseCount: d.courseCount,
        countText: d.countText ?? '',
        courses: JSON.parse(d.coursesJson || '[]') as WeekListCourseItem[],
        grey: d.grey === 1,
      }));
    } catch (e) {
      console.error('WidgetCards: WeekViewCard parseDays failed', e);
      return [];
    }
  }

  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { console.error('WidgetCards: parseScheme failed', e); return {}; }
  }

  private schemeBg(): string { return this.parseScheme()['bg'] || '#FDFCFF'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
  private schemePrimaryContainer(): string { return this.parseScheme()['primaryContainer'] || '#EADDFF'; }
  private schemeOnPrimaryContainer(): string { return this.parseScheme()['onPrimaryContainer'] || '#1C1B1F'; }
  private schemeSurfaceContainer(): string { return this.parseScheme()['surfaceContainer'] || '#F3EDF7'; }
  private schemeSurfaceVariant(): string { return this.parseScheme()['surfaceVariant'] || '#E7E0EC'; }
}

// ═══════════════════════════════════════════════════════
// WeekGridWidgetCard — 7列时间网格 (4×4, 2×4)
// 复刻 WidgetContent.kt: WeekGridContent + WeekGridWidgetProvider renderBitmap
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct WeekGridWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  /** 本实例 formId — 由扩展进程随 FormBindingPayload 下发, 配置按钮经 router 拉起编辑页 */
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('maxNode') maxNode: number = 12;
  @LocalStorageProp('dayCount') dayCount: number = 7;
  @LocalStorageProp('wDp') wDp: number = 320;
  @LocalStorageProp('hDp') hDp: number = 280;
  @LocalStorageProp('dayW') dayW: number = 36;
  @LocalStorageProp('slotH') slotH: number = 20;
  @LocalStorageProp('perNodeHeight') perNodeHeight: number = 40;
  @LocalStorageProp('headerH') headerH: number = 56;
  @LocalStorageProp('timeW') timeW: number = 40;
  /** legacy 表头隐藏时间副行 — Android WeekGridWidgetProvider.kt:648 rowH>18 && !widgetHeaderHideTime */
  @LocalStorageProp('hideTime') hideTime: number = 0;
  @LocalStorageProp('outerPad') outerPad: number = 6;
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('slotsJson') slotsJson: string = '[]';
  /** 小组件显示别名 — 1 = 用别名, 0 = 用原名 (对齐 Android AppPrefs.isWidgetUseAlias) */
  @LocalStorageProp('useAlias') useAlias: number = 0;
  /**
   * 竖排标点优化 — 1 = 方案B(（）《》替换为竖排形态直立), 0 = 方案A'(标点旋转)。
   * 通道对齐 useAlias: payload key = 'vertPunct' (0/1),
   * 语义对齐 Android AppPrefs.isVertPunctReplace(默认 false → 0)。
   */
  @LocalStorageProp('vertPunct') vertPunct: number = 0;
  /** 网格分隔线层参数 — FormAbility 读 ScheduleDisplayPrefs 注入 (Android #159 widget 口径) */
  @LocalStorageProp('showSeparators') showSeparators: number = 0;
  /** 行/列间隙 (dp 约等于 vp) */
  @LocalStorageProp('gapH') gapH: number = 1.5;
  @LocalStorageProp('gapW') gapW: number = 2.5;
  /** 长课间行集合 (显示行下标 JSON 数组) 与薄带厚度 — longBreakSpacing 开才非空 */
  @LocalStorageProp('mealRowsJson') mealRowsJson: string = '[]';
  @LocalStorageProp('mealGapExtra') mealGapExtra: number = 24;
  /** WeekGrid 最小档 — 1 = 内嵌今日脸 (Android weekGridMinimumTodayData) */
  @LocalStorageProp('minMode') minMode: number = 0;
  /** 档位标记 — 1 = 「·小」变体 (Android WidgetVariant.SMALL), 0 = 全量档 */
  @LocalStorageProp('smallVariant') smallVariant: number = 0;
  /** 卡片实测宽 (vp) — 150vp 升档闸读它 (Android WeekGridWidgetProvider.kt:135 的 wDp < 150f) */
  @State cardW: number = 0;
  /** 卡片实测高 (vp) — 升档后行高几何按真容器重算 (provider 下发的是档位典型值) */
  @State cardH: number = 0;
  /** 全周无课时的学期外空态；学期前有预习课时仍显示网格。 */
  @LocalStorageProp('semesterStatus') semesterStatus: number = 0;
  /**
   * 整周七天是否有课 — 1 = 有, 0 = 没有, -1 = 未下发。
   * Android WeekGridWidgetProvider.renderBitmap 的占位判定看 data.days 七天全量, 可见星期
   * 只收窄列; daysJson 只装可见列, 所以由下发端按七天全量算好这个标量。
   * 缺省 -1 时退回按 daysJson 判定, 升级前留在桌面上的旧绑定数据显示不变。
   */
  @LocalStorageProp('weekHasCourses') weekHasCourses: number = -1;
  /** 灰显删除线样式 (Android getHolidayStyle==strikethrough) */
  @LocalStorageProp('strike') strike: number = 0;
  /** 外观 v110 — 课程小色标 / 全透明档 / 课程块填充 alpha (Android WeekGrid appearanceScheme 分支) */
  @LocalStorageProp('courseMarker') courseMarker: number = 0;
  @LocalStorageProp('minimal') minimal: number = 0;
  @LocalStorageProp('courseFillAlpha') courseFillAlpha: number = -1;

  build() {
    Column() {
      Column() {
        if (this.minMode === 1 && !this.gridFullFace()) {
          // WeekGrid 最小档 2*2 — 直接内嵌今日课程脸, 仅去导航钮 (Android pushTodayData
          // receiverClass=null 同构: 数据与脸完全同源, 唯按钮区退场)
          TodayWidgetCard({ navButtons: 0 })
        } else if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable || this.weekEmpty()) {
          this.EmptyTableState()
        } else {
          this.GridContent()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg())
      .borderRadius('18vp')
      .padding('6vp')
      // 实测卡宽 — 「·小」档 150vp 升档闸 (Android computeSizeDp 的 wDp 对应物)
      .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
        this.cardW = newSize.width as number;
        this.cardH = newSize.height as number;
      })
      // 周网格卡片整卡点击 → 课表页
      .onClick(() => {
        postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }

  /**
   * 整周无课 → 占位文案; 整周有课 → 画网格, 哪怕可见列全空。
   * Android: data.days.isEmpty() || data.days.all { it.courses.isEmpty() }, days 恒为七天。
   */
  private weekEmpty(): boolean {
    if (this.weekHasCourses === 1) { return false; }
    if (this.weekHasCourses === 0) { return true; }
    const days: WeekGridDayItem[] = this.parseDays();
    return days.length === 0 || days.every((day: WeekGridDayItem): boolean => day.courses.length === 0);
  }

  /**
   * 150vp 升档闸 — 逐条移植 Android WeekGridWidgetProvider.kt:135
   * (variant == SMALL && wDp < 150f 才走今日脸)。provider 取不到真实宽时双脸下发,
   * 卡内实测宽 ≥150vp 升档回全量网格; 未测到宽 (cardW=0) 保持今日脸不回归。
   */
  private gridFullFace(): boolean {
    return this.smallVariant === 1 && this.cardW >= 150;
  }

  /** 升档后几何按实测宽重算 — provider 下发的 wDp 是档位典型值, 实测宽才是真容器 */
  private effWDp(): number {
    return this.cardW > 0 ? this.cardW : this.wDp;
  }

  /** 升档后列宽重算 — 与 provider dayW 公式同构 (bodyW - timeW - gapW*(n+1)) / n */
  private effDayW(): number {
    if (this.cardW <= 0) { return this.dayW; }
    const n: number = Math.min(Math.max(this.dayCount, 1), 7);
    const bodyW: number = this.effWDp() - this.outerPad * 2;
    return Math.max((bodyW - this.timeW - this.gapW * (n + 1)) / n, 10);
  }

  /** 升档后几何高 — 实测高优先, 未测到回退 provider 典型值 */
  private effHDp(): number {
    return this.cardH > 0 ? this.cardH : this.hDp;
  }

  /** 升档后行高重算 — 与 provider slotH 公式同构 (bodyH - gapH*(maxNode+1) - 餐段带) / maxNode */
  private effSlotH(): number {
    if (this.cardH <= 0) { return this.slotH; }
    let mealBreakCount: number = 0;
    const rows: number[] = this.mealRows();
    for (const r of rows) {
      if (r >= 0 && r < this.maxNode - 1) { mealBreakCount++; }
    }
    const totalGapH: number = this.gapH * (this.maxNode + 1);
    return Math.max((this.bodyH() - totalGapH - this.mealGapExtra * mealBreakCount) / this.maxNode, 3);
  }

  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder EmptyTableState() {
    Column() {
      Text(this.semesterStatus !== 0
        ? (this.semesterStatus === 1 ? $r('app.string.semester_not_started') : $r('app.string.semester_ended'))
        : (this.hasTable ? $r('app.string.widget_week_no_course') : $r('app.string.widget_create_schedule')))
        .fontSize('15fp')
        .fontWeight(FontWeight.Bold)
        .fontColor(this.schemeOnSurface())
      // 第二行: 学期外提示 / 本周无课时好好休息 / 没有课表时打开应用
      Column().height('4vp')
      Text(this.semesterStatus !== 0
        ? $r('app.string.today_semester_out_hint')
        : (this.hasTable ? $r('app.string.today_rest') : $r('app.string.widget_open_sleepy')))
        .fontSize('11fp')
        .fontColor(this.schemeOnSurfaceVariant())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder GridContent() {
    Column() {
      // ── Header row ──
      Row() {
        Stack() {
          Row()
            .width(`${this.timeW}vp`)
            .height(`${this.headerH}vp`)
            .backgroundColor(this.schemeBg())
            .borderRadius('14vp')
          if (this.semesterStatus === 1) {
            Text($r('app.string.semester_not_started'))
              .fontSize('9fp')
              .fontColor(this.schemeOnSurfaceVariant())
          }
        }
        .width(`${this.timeW}vp`)
        .height(`${this.headerH}vp`)

        ForEach(this.parseDays(), (day: WeekGridDayItem) => {
          Column() {
            Text(day.dayName)
              .fontSize('9fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(day.isToday ? this.schemePrimary() : this.schemeOnSurface())
            if (day.dateStr) {
              Text(day.dateStr)
                .fontSize('7fp')
                .fontColor(this.schemeOnSurfaceVariant())
            } else {
              Text(day.courseCount > 0 ? `${day.courseCount}` : '—')
                .fontSize('7fp')
                .fontColor(this.schemeOnSurfaceVariant())
            }
          }
          .width(`${this.effDayW()}vp`)
          .height(`${this.headerH}vp`)
          .padding({ left: '1vp', right: '1vp' })
          .backgroundColor(day.isToday ? this.schemePrimaryContainer() : this.schemeBg())
          .margin({ left: `${this.gapW}vp` })
          .borderRadius('14vp')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }, (day: WeekGridDayItem) => `wgh-${JSON.stringify(day)}`)
      }
      .width('100%')
      .height(`${this.headerH}vp`)
      .alignItems(VerticalAlign.Center)

      // ── Body: time column + day columns + 分隔线层 (Android #159 widget 口径, commit 0440e106d) ──
      Stack() {
        // 今日列底色层 — Android bgToday = primaryContainer, alpha 40, body 全高
        Stack() {
          ForEach(this.parseDays(), (day: WeekGridDayItem, idx: number) => {
            if (day.isToday === 1) {
              Row()
                .width(`${this.effDayW()}vp`)
                .height(`${this.bodyH()}vp`)
                .backgroundColor(this.schemePrimaryContainer())
                .opacity(40 / 255)
                .margin({ left: `${this.dayColX(idx)}vp` })
            }
          }, (day: WeekGridDayItem) => `wgtoday-${JSON.stringify(day)}`)
        }
        .width('100%')
        .height('100%')
        .alignContent(Alignment.TopStart)

        // 分隔线层 — showSeparators 门控; 横线 boundaryLineY 口径, 竖线 verticalSegments 断口
        if (this.showSeparators === 1) {
          Stack() {
            ForEach(this.hLines(), (l: WeekGridLineItem) => {
              Row()
                .width(`${l.w}vp`)
                .height('0.7vp')
                .backgroundColor(this.schemeSurfaceVariant())
                .opacity(90 / 255)
                .margin({ top: `${l.y}vp`, left: `${this.timeW}vp` })
            }, (l: WeekGridLineItem) => `whl-${JSON.stringify(l)}`)
            ForEach(this.vLines(), (l: WeekGridLineItem) => {
              Column()
                .width('0.7vp')
                .height(`${l.h}vp`)
                .backgroundColor(this.schemeSurfaceVariant())
                .opacity(90 / 255)
                .margin({ top: `${l.y}vp`, left: `${l.x}vp` })
            }, (l: WeekGridLineItem) => `wvl-${JSON.stringify(l)}`)
          }
          .width('100%')
          .height('100%')
          .alignContent(Alignment.TopStart)
        }

        // 内容层 — time + day columns (几何 = Android rowTop/colX 口径)
        Stack() {
          Row() {
            // Time column
            Column() {
              Stack() {
                ForEach(this.parseSlots(), (slot: WeekGridSlotItem) => {
                  Column() {
                    Text(`${slot.period}`)
                      .fontSize(`${Math.min(Math.max(this.effSlotH() * 0.4, 8), 13)}fp`)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.schemeOnSurface())
                    if (this.effSlotH() > 18 && this.hideTime !== 1) {
                      Text(slot.start)
                        .fontSize(`${Math.min(Math.max(this.effSlotH() * 0.2, 4), 7)}fp`)
                        .fontColor(this.schemeOnSurfaceVariant())
                    }
                  }
                  .width(`${this.timeW - 4}vp`)
                  .height(`${this.effSlotH()}vp`)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)
                  .margin({ top: `${this.slotTop(slot.period)}vp` })
                }, (slot: WeekGridSlotItem) => `wgs-${JSON.stringify(slot)}`)
              }
              .width('100%')
              .height('100%')
              .alignContent(Alignment.TopStart)
            }
            .width(`${this.timeW}vp`)
            .height('100%')
            .padding({ right: '4vp' })
            .alignItems(HorizontalAlign.Center)

            // day columns
            ForEach(this.parseDays(), (day: WeekGridDayItem) => {
              Column() {
                Stack() {
                  ForEach(this.buildCourseCards(day), (card: WeekGridCardItem) => {
                    Column() {
                      if (this.effSlotH() >= 9) {
                        Column() {
                          this.VerticalNameBlock(card, this.verticalLayoutOf(card), this.verticalState())
                        }
                        .width('100%')
                        .layoutWeight(1)
                        if (card.room !== '') {
                          this.RoomBadge(card)
                        }
                      }
                    }
                    .width(`${this.effDayW() * card.laneW}vp`)
                    .height(`${card.cardHeight}vp`)
                    .margin({ top: `${card.topOffset}vp`, left: `${this.effDayW() * card.laneStart}vp` })
                    .backgroundColor(withAlpha(card.bgColor, this.gridCardAlpha(card.grey)))
                    .border({ width: '0.5vp', color: withAlpha(card.bgColor, 80 / 255) })
                    .borderRadius('10vp')
                    .padding('4vp')
                    .justifyContent(FlexAlign.Center)
                    .alignItems(HorizontalAlign.Center)
                    .onClick(() => {
                      postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
                    })
                  }, (card: WeekGridCardItem) => `wgc-${JSON.stringify(card)}|${this.verticalStateKey()}`)
                }
                .width('100%')
                .height('100%')
                .alignContent(Alignment.TopStart)
              }
              .width(`${this.effDayW()}vp`)
              .height('100%')
              .margin({ left: `${this.gapW}vp` })
            }, (day: WeekGridDayItem) => `wgd-${JSON.stringify(day)}`)
          }
          .width('100%')
          .height('100%')
          .alignItems(VerticalAlign.Top)
        }
        .width('100%')
        .height('100%')
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  /** 竖排管线测量器(懒建) — MeasureUtils 适配, 失败自动退回估算 */
  private vertMeasurer: TextMeasurer | null = null;
  /** 竖排状态记忆化 key — payload/几何变化时重算 */
  private vertKey: string = '';
  private vertHasState: boolean = false;
  private vertState: VerticalTableState | null = null;

  /** 竖排管线测量器 — MeasureUtils 适配, 失败自动退回估算 */
  private ensureMeasurer(): TextMeasurer {
    if (this.vertMeasurer === null) {
      this.vertMeasurer = new CardTextMeasurer((): UIContext => this.getUIContext());
    }
    return this.vertMeasurer;
  }

  /**
   * 全表统一字号 + 每课布局 — 对齐 Android WeekGridWidgetProvider 第 668-707 行:
   *   每卡按 课名可用高度/token 单位高度 算理想字号 → 全表取最小 → 所有卡同一字号;
   *   下限 11(可读下限), 上限 = min(表头字号 cap, 列内宽×0.92)。
   * 预算遍历全部课程(不筛冲突被遮的课, 与 Android 一致)。
   */
  private verticalState(): VerticalTableState {
    const useVertForms: boolean = this.vertPunct === 1;
    const key: string = `${this.daysJson}|${useVertForms}|${this.useAlias}|${this.effDayW()}|${this.effSlotH()}|${this.headerH}|${this.maxNode}|${this.gapH}|${this.mealGapExtra}|${this.mealRowsJson}`;
    if (this.vertHasState && this.vertKey === key && this.vertState !== null) {
      return this.vertState;
    }

    const measurer: TextMeasurer = this.ensureMeasurer();
    const nameMin: number = 11;   // Android nameMinDp = 11dp 可读下限
    const nameMaxDp: number = Math.min(this.headerH * 0.24, 13);  // 不超表头「周一」字号
    // 列内卡宽 = dayW - 列 padding 1vp×2 - 卡 padding 2vp×2 (Android 用 dayW-8, 本卡实际盒宽是 dayW-6)
    const dayAvailW: number = Math.max(this.effDayW() - 8, 8);
    const nameCeil: number = Math.min(nameMaxDp, dayAvailW * 0.92);

    // 预算阶段: 每课的 token 化课名与可用高度
    const budgets: CourseVerticalBudget[] = [];
    const days: WeekGridDayItem[] = this.parseDays();
    for (let i = 0; i < days.length; i++) {
      const courses: WeekGridCourseItem[] = days[i].courses;
      for (let j = 0; j < courses.length; j++) {
        const c: WeekGridCourseItem = courses[j];
        const startIdx: number = Math.max(c.startNode - 1, 0);
        const step: number = Math.min(Math.max(c.step, 1), Math.max(this.maxNode - startIdx, 1));
        const cardH: number = this.effSlotH() * step + this.gapH * (step - 1);
        // 卡内 padding 4vp×2; 有教室时底部预留角标带 (Android roomReserveH = min(nameMin*0.7, availCardHPre*0.35))
        const roomReserve: number = gridRoomReserve(cardH, c.room !== '');
        const availCardH: number = Math.max(cardH - 8 - roomReserve, 0);
        const budget = new CourseVerticalBudget();
        budget.id = c.id;
        budget.availHeightPx = availCardH;
        budget.tokens = tokenizeName(displayNameOf(c.courseName, c.alias, this.useAlias === 1), useVertForms);
        budgets.push(budget);
      }
    }

    const specs: VerticalCardSpec[] = [];
    for (let i = 0; i < budgets.length; i++) {
      const spec = new VerticalCardSpec();
      spec.availHeightPx = budgets[i].availHeightPx;
      spec.tokens = budgets[i].tokens;
      specs.push(spec);
    }
    const size: number = unifiedFontSizePx(specs, measurer, nameMin, nameCeil);

    const state: VerticalTableState = new VerticalTableState();
    state.unifiedSize = size;
    state.useVertForms = useVertForms;
    state.ellipsisChar = useVertForms ? ELLIPSIS_VERTICAL : ELLIPSIS_HORIZONTAL;
    for (let i = 0; i < budgets.length; i++) {
      state.layouts.set(budgets[i].id, layoutVerticalName(
        budgets[i].tokens, budgets[i].availHeightPx, size, measurer, useVertForms));
    }

    this.vertKey = key;
    this.vertState = state;
    this.vertHasState = true;
    return state;
  }

  /** 竖排排版输入摘要 — 课名块按值接收排版结果, 字号或格子尺寸变了必须重建 */
  private verticalStateKey(): string {
    return `${this.verticalState().unifiedSize}|${this.effDayW()}|${this.effSlotH()}|${this.vertPunct}|${this.useAlias}`;
  }

  /** 单卡布局 — 缓存恰好缺失时现场补算(正常路径全部来自 verticalState 缓存) */
  private verticalLayoutOf(card: WeekGridCardItem): VerticalLayout {
    const state: VerticalTableState = this.verticalState();
    const found: VerticalLayout | undefined = state.layouts.get(card.id);
    if (found !== undefined) {
      return found;
    }
    return layoutVerticalName(
      tokenizeName(this.cardDisplayName(card), state.useVertForms),
      Math.max(card.cardHeight - 8 - gridRoomReserve(card.cardHeight, card.room !== ''), 0),
      state.unifiedSize,
      this.ensureMeasurer(),
      state.useVertForms);
  }

  /**
   * 竖排课名块 — CJK/替换后标点直立逐字纵排(行高=字号, 步进与 Android drawText 逐字推进一致);
   * 拉丁组≥2 与未替换标点整块顺时针旋转 90°(盒高 = 旋转后的视觉高度 = 文本横向宽度)。
   * 块在卡内居中(Android nameBlockTop 居中同义); 截断省略号由布局期决定。
   */
  @Builder
  VerticalNameBlock(card: WeekGridCardItem, layout: VerticalLayout, state: VerticalTableState) {
    Column() {
      ForEach(layout.items, (item: VerticalItem) => {
        if (item.type === TT_CJK) {
          Text(item.text)
            .fontSize(`${item.sizePx}vp`)
            .lineHeight(`${item.sizePx}vp`)
            .fontWeight(FontWeight.Bold)
            .fontColor(card.isDarkOn ? '#FFFFFF' : '#1D1B20')
            .opacity(card.grey === 1 ? 153 / 255 : 1)
            .decoration({ type: (card.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
        } else {
          // 旋转项: 盒宽略大于字高防裁切, 盒高 = 文本宽度(旋转后即视觉高度)
          Stack() {
            Text(item.text)
              .fontSize(`${item.sizePx}vp`)
              .maxLines(1)
              .fontWeight(FontWeight.Bold)
              .fontColor(card.isDarkOn ? '#FFFFFF' : '#1D1B20')
              .rotate({ x: 0, y: 0, z: 1, angle: 90 })
              .opacity(card.grey === 1 ? 153 / 255 : 1)
              .decoration({ type: (card.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
          }
          .width(`${item.sizePx * 1.4}vp`)
          .height(`${item.heightPx}vp`)
        }
      }, (item: VerticalItem, idx: number) => `vni-${JSON.stringify(item)}|${idx}`)
      if (layout.showEllipsis) {
        Text(state.ellipsisChar)
          .fontSize(`${state.unifiedSize}vp`)
          .lineHeight(`${state.unifiedSize}vp`)
          .fontWeight(FontWeight.Bold)
          .fontColor(card.isDarkOn ? '#FFFFFF' : '#1D1B20')
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  /** 卡片上的课程展示名 — 别名开关开时用别名, 否则原名 (对齐 Android displayName) */
  private cardDisplayName(card: WeekGridCardItem): string {
    return displayNameOf(card.courseName, card.alias, this.useAlias === 1);
  }

  /** 教室角标 — 底部横排小字, 半透明; 对齐 Android WeekGridWidgetProvider 教室分支 (alpha 160, 删除线与课名同口径) */
  @Builder RoomBadge(card: WeekGridCardItem) {
    Column() {
      Text(card.room)
        .fontSize(`${this.roomBadgeSize(card)}vp`)
        .fontColor(card.isDarkOn ? '#FFFFFF' : '#1D1B20')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.Center)
        .opacity(160 / 255)
        .decoration({ type: (card.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
    }
    .width('100%')
    .height(`${gridRoomReserve(card.cardHeight, true)}vp`)
    .justifyContent(FlexAlign.Center)
  }

  /** 教室角标字号 (vp) — 对齐 Android: clamp(课名统一字号×0.62, 5, 8), 再钳在预留带 ≤ reserveH/1.1 内 (weekGridRoomLabelLayout) */
  private roomBadgeSize(card: WeekGridCardItem): number {
    const requested: number = Math.min(Math.max(this.verticalState().unifiedSize * 0.62, 5), 8);
    return Math.min(requested, gridRoomReserve(card.cardHeight, true) / 1.1);
  }

  private buildCourseCards(day: WeekGridDayItem): WeekGridCardItem[] {
    const cards: WeekGridCardItem[] = [];
    const courses = [...day.courses].sort((a, b) => a.startNode - b.startNode);
    for (const c of courses) {
      const startIdx = Math.max(c.startNode - 1, 0);
      const step = Math.min(Math.max(c.step, 1), this.maxNode - startIdx);
      const cardHeight = this.effSlotH() * step + this.gapH * (step - 1);
      const topOffset = this.rowTopRel(startIdx);

      cards.push({
        id: c.id,
        courseName: c.courseName,
        alias: c.alias,
        startNode: c.startNode,
        step: step,
        cardHeight: cardHeight,
        topOffset: topOffset,
        bgColor: c.bgColor,
        isDarkOn: c.isDarkOn === 1,
        laneStart: c.laneStart ?? 0,
        laneW: c.laneW ?? 1,
        room: c.room ?? '',
        grey: c.grey ?? 0,
      });
    }
    return cards;
  }

  // ═══ 分隔线/长课间几何 — Android #159 widget 口径 (commit 0440e106d) ═══
  /** 长课间行集合 — mealRowsJson 容错解析 */
  private mealRows(): number[] {
    try { return JSON.parse(this.mealRowsJson) as number[]; } catch (e) { return []; }
  }

  /** row 之上的长课间数 — Android mealBreakAfterRows.count { it + 1 <= rowIndex } */
  private mealCountBelow(row: number): number {
    let n: number = 0;
    const rows: number[] = this.mealRows();
    for (let i = 0; i < rows.length; i++) {
      if (rows[i] < row) { n++; }
    }
    return n;
  }

  /** 行顶(相对 body 顶) — Android rowTop(row) 减 bodyTop */
  private rowTopRel(row: number): number {
    return this.gapH + row * (this.effSlotH() + this.gapH) + this.mealCountBelow(row) * this.mealGapExtra;
  }

  /** body 高 — Android weekGridBodyGeomPx 口径 */
  private bodyH(): number {
    return Math.max(this.effHDp() - this.outerPad * 2 - this.headerH, 20);
  }

  /** 第 idx 天列左缘 x (相对 body 左) — Android colX */
  private dayColX(idx: number): number {
    return this.timeW + this.gapW + idx * (this.effDayW() + this.gapW);
  }

  /** 横线总宽 — Android 画到最后一列右缘 */
  private dayAreaW(): number {
    return this.dayCount * (this.effDayW() + this.gapW);
  }

  /** Android #159 boundaryLineY: 首末线在 body 边缘间隙中点, 长休下边界原位, 普通格间取间隙中点 */
  private boundaryLineY(b: number): number {
    if (b <= 0) { return this.gapH / 2; }
    if (b >= this.maxNode) { return this.bodyH() - this.gapH + this.gapH / 2; }
    const rows: number[] = this.mealRows();
    for (let i = 0; i < rows.length; i++) {
      if (rows[i] === b - 1) { return this.rowTopRel(b); }
    }
    return this.rowTopRel(b) - this.gapH / 2;
  }

  /** 长休 band 集合 (相对 body) — Android mealBreakBands 同口径 */
  private mealBandsRel(): Span[] {
    const out: Span[] = [];
    const rows: number[] = this.mealRows();
    for (let i = 0; i < rows.length; i++) {
      const r: number = rows[i];
      if (r < this.maxNode - 1) {
        out.push(new Span(this.rowTopRel(r) + this.effSlotH(), this.rowTopRel(r + 1)));
      }
    }
    return out;
  }

  /** 横线清单 — 边界 0..maxNode 全量 + 长休 band.start 双线 */
  private hLines(): WeekGridLineItem[] {
    const out: WeekGridLineItem[] = [];
    for (let b = 0; b <= this.maxNode; b++) {
      out.push({ x: this.timeW, y: this.boundaryLineY(b), w: this.dayAreaW(), h: 0.7 });
    }
    const rows: number[] = this.mealRows();
    for (let i = 0; i < rows.length; i++) {
      const r: number = rows[i];
      if (r < this.maxNode - 1) {
        out.push({ x: this.timeW, y: this.rowTopRel(r) + this.effSlotH(), w: this.dayAreaW(), h: 0.7 });
      }
    }
    return out;
  }

  /** 竖线清单 — 每天列左右缘, verticalSegments 在长休带断开 */
  private vLines(): WeekGridLineItem[] {
    const out: WeekGridLineItem[] = [];
    const segs: Span[] = verticalSegments(0, this.bodyH() - this.gapH, this.mealBandsRel());
    for (let idx = 0; idx < this.dayCount; idx++) {
      for (let s = 0; s < segs.length; s++) {
        const seg: Span = segs[s];
        out.push({ x: this.dayColX(idx) - 0.35, y: seg.start, w: 0.7, h: seg.end - seg.start });
        out.push({ x: this.dayColX(idx) + this.effDayW() - 0.35, y: seg.start, w: 0.7, h: seg.end - seg.start });
      }
    }
    return out;
  }

  /** 时间列第 period 格顶 — Android rowTop(period-1) */
  private slotTop(period: number): number {
    return this.rowTopRel(period - 1);
  }

  private parseDays(): WeekGridDayItem[] {
    try {
      const raw = JSON.parse(this.daysJson) as Record<string, Object>[];
      const result: WeekGridDayItem[] = [];
      for (let i = 0; i < raw.length; i++) {
        const d = raw[i];
        const coursesRaw = (d['coursesJson'] as string) || '[]';
        const day: WeekGridDayItem = {
          dow: (d['dow'] as number) ?? 0,
          isToday: (d['isToday'] as number) ?? 0,
          dayName: (d['dayName'] as string) ?? '',
          dateStr: (d['dateStr'] as string) ?? '',
          courseCount: (d['courseCount'] as number) ?? 0,
          courses: JSON.parse(coursesRaw) as WeekGridCourseItem[]
        };
        result.push(day);
      }
      return result;
    } catch (e) {
      console.error('WidgetCards: WeekGridCard parseDays failed', e);
      return [];
    }
  }

  private parseSlots(): WeekGridSlotItem[] {
    try {
      return JSON.parse(this.slotsJson) as WeekGridSlotItem[];
    } catch (e) {
      console.error('WidgetCards: WeekGridCard parseSlots failed', e);
      return [];
    }
  }

  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { console.error('WidgetCards: parseScheme failed', e); return {}; }
  }

  /** 外观 v110 — Android WeekGridWidgetProvider appearanceScheme: bgSurface/bgContainer 都取 appearanceScheme.bg */
  private schemeBg(): string { return this.parseScheme()['bg'] || this.parseScheme()['surfaceContainer'] || '#F3EDF7'; }

  /** 课程块 alpha — Android WeekGridWidgetProvider:470-480: 基线 200/255 (灰 120/255);
   * v110 appearanceScheme 只换 bg/fg, 课程块不吃 courseFillAlpha/marker (网格无 drawCourse) */
  private gridCardAlpha(grey: number): number {
    return (grey === 1 ? 120 : 200) / 255;
  }

  private schemeSurface(): string { return this.parseScheme()['surface'] || '#FFFBFE'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
  private schemeSurfaceContainer(): string { return this.parseScheme()['surfaceContainer'] || '#F3EDF7'; }
  private schemeSurfaceVariant(): string { return this.parseScheme()['surfaceVariant'] || '#E7E0EC'; }
  private schemePrimaryContainer(): string { return this.parseScheme()['primaryContainer'] || '#EADDFF'; }
  private schemeOnPrimaryContainer(): string { return this.parseScheme()['onPrimaryContainer'] || '#1C1B1F'; }
}

// ═══════════════════════════════════════════════════════
// TwoDayWidgetCard — 今明两天 (2×4)
// 复刻 WidgetContent.kt: TwoDayContent / TwoDayDayHeader / TwoDayCourseRow
// ═══════════════════════════════════════════════════════
// @Entry is intentionally omitted: each form uses its dedicated source in form_config.json.
// Keep these components reusable for preview/testing without registering multiple entries.
@Component
export struct TwoDayWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  /** 本实例 formId — 由扩展进程随 FormBindingPayload 下发, 配置按钮经 router 拉起编辑页 */
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';
  /** 小组件显示别名 — 1 = 用别名, 0 = 用原名 (对齐 Android AppPrefs.isWidgetUseAlias) */
  @LocalStorageProp('useAlias') useAlias: number = 0;
  /** 强制滚动 (实验) — 1 = 全列表可滚, 0 = FIXED 窗口 (Android forceScroll 同款闸) */
  @LocalStorageProp('scrollEnabled') scrollEnabled: number = 0;
  /** 学期外屏幕 — 0 在学期内, 1 学期未开始, 2 学期已结束 (Android renderTwoDay 学期外分支) */
  @LocalStorageProp('semesterStatus') semesterStatus: number = 0;
  /** 列头日期显示闸 — 1 = 显示 (对齐 Android AppPrefs.isShowDate, renderTwoDay:1390) */
  @LocalStorageProp('showDate') showDate: number = 1;
  /** 灰显删除线样式 (Android getHolidayStyle==strikethrough) */
  @LocalStorageProp('strike') strike: number = 0;
  /** 外观 v110 — 课程小色标 / 全透明档 / 课程块填充 alpha (Android Scheme v110 三标记) */
  @LocalStorageProp('courseMarker') courseMarker: number = 0;
  @LocalStorageProp('minimal') minimal: number = 0;
  @LocalStorageProp('courseFillAlpha') courseFillAlpha: number = -1;
  /** 外观 v110 — 剩余课程胶囊开关 (Android computeTwoDayWindowInputs showCapsule, 默认 true) */
  @LocalStorageProp('showCapsule') showCapsule: number = 1;
  /** 列内容区实测高 (vp) — FIXED 窗口预算 (Android availH = hDp - 44 卡面同源) */
  @State colH: number = 0;
  /** 窗口记忆化 — 键含列号与今天列标记 (今天列 TIME_WINDOW / 其他列 HEAD) */
  private winMemo: Map<string, WindowResult> = new Map();
  build() {
    Column() {
      Column() {
        if (this.loading) {
          this.LoadingState()
        } else if (!this.hasTable) {
          this.EmptyTableState()
        } else if (this.semesterStatus !== 0) {
          this.OutOfSemesterState()
        } else {
          this.DayColumns()
        }
        if (this.windowsActive()) {
          this.TwoDayConfigureFooter()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.schemeBg())
      .borderRadius('20vp')
      .padding('12vp')
      // 两日卡片整卡点击 → 课表页
      .onClick(() => {
        postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Start)
  }
  @Builder LoadingState() {
    Column() {
      LoadingProgress()
        .width('32vp')
        .height('32vp')
        .color(this.schemePrimary())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
  @Builder EmptyTableState() {
    Column() {
      Text($r('app.string.widget_create_schedule'))
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
  /** 学期外屏幕 — 状态标题 + 提示行 (Android renderTwoDayRegular:1349-1361) */
  @Builder OutOfSemesterState() {
    Column() {
      Text(this.semesterStatus === 1 ? $r('app.string.semester_not_started') : $r('app.string.semester_ended'))
        .fontSize('15fp')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.schemeOnSurface())
      Column().height('4vp')
      Text($r('app.string.today_semester_out_hint'))
        .fontSize('11fp')
        .fontColor(this.schemeOnSurfaceVariant())
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
  }
  /** 左右两栏 (Android renderTwoDayRegular:1364-1366): 每天一列, 中间竖直分隔 */
  @Builder DayColumns() {
    Row() {
      ForEach(this.parseDays(), (day: TwoDayItem, dayIdx: number) => {
        Column() {
          // 列头: 标题 + 日期 (showDate 闸 — Android renderTwoDayRegular:1390)
          Row() {
            Text(day.title)
              .fontSize('12fp')
              .fontWeight(FontWeight.Bold)
              .fontColor(this.schemePrimary())
            if (this.showDate === 1) {
              Row().width('6vp')
              Text(day.dayLabel)
                .fontSize('10fp')
                .fontColor(this.schemeOnSurfaceVariant())
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          Column().height('6vp')
          // 列内容 + 底部「+N」胶囊 overlay (胶囊画在内容层上方, Android:1472-1474 同层)
          Stack({ alignContent: Alignment.Bottom }) {
            Column() {
              if (this.colH > 0) {
                if (this.allDoneCol(day, dayIdx)) {
                  // ALL_DONE 列不画课程行 — 「+0」胶囊是唯一结束标记 (Android:1399-1401)
                } else if (this.colRows(day, dayIdx).length === 0) {
                  Text($r('app.string.no_course'))
                    .fontSize('11fp')
                    .fontColor(this.schemeOnSurfaceVariant())
                } else {
                  List() {
                    ForEach(this.colRows(day, dayIdx), (row: TwoDayRowItem, rowIdx: number) => {
                      ListItem() {
                        if (row.laneCount <= 1) {
                          this.TwoDayCourseBlock(row.courses[0], day.dayOfWeek, rowIdx === 0 ? '0vp' : '6vp')
                        } else {
                          Row({ space: '5vp' }) {
                            ForEach(this.laneIndexes(row.laneCount), (lane: number) => {
                              Row() {
                                // 栏间浅细竖线 — Android renderTwoDayRegular:1520-1530 sepColor 同 Today
                                if (lane > 0) {
                                  Divider()
                                    .vertical(true)
                                    .strokeWidth(1)
                                    .height(`${this.twoDayLaneRowHeightVp(row)}vp`)
                                    .color(separatorHex(this.schemeOnSurface(), this.minimal === 1))
                                    .margin({ right: '2vp' })
                                }
                                Column() {
                                  ForEach(this.laneCourses(row, lane), (course: TwoDayCourseItem, stackIdx: number) => {
                                    this.TwoDayCourseBlock(course, day.dayOfWeek, stackIdx === 0 ? '0vp' : '3vp')
                                  }, (course: TwoDayCourseItem) => `wtdl-${JSON.stringify(course)}|${dayIdx}`)
                                }
                                .layoutWeight(1)
                                .alignItems(HorizontalAlign.Start)
                              }
                              .layoutWeight(1)
                              .alignItems(VerticalAlign.Top)
                            }, (lane: number) => `wtdlane-${lane}|${dayIdx}`)
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Top)
                          .margin({ top: rowIdx === 0 ? '0vp' : '6vp' })
                        }
                      }
                    }, (row: TwoDayRowItem, rowIdx: number) => `wtdr-${JSON.stringify(row)}|${dayIdx}|${rowIdx === 0}`)
                  }
                  .width('100%')
                  .height('100%')
                  .scrollBar(BarState.Off)
                }
              }
            }
            .width('100%')
            .height('100%')
            .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
              this.colH = newSize.height as number;
            })
            // 「+N」胶囊 — 每列独立恒画 (+0 = 结束标记, Android:1461-1478)
            if (this.windowsActive() && this.showCapsule === 1) {
              Text(`+${this.hiddenCol(day, dayIdx)}`)
                .fontSize('11fp')
                .fontWeight(FontWeight.Bold)
                .fontColor(this.schemeOnSurfaceVariant())
                .backgroundColor(this.schemeSurfaceVariant())
                .borderRadius('9vp')
                .padding({ left: '8vp', right: '8vp', top: '2vp', bottom: '2vp' })
                .shadow(this.minimal === 1
                  ? { radius: 1, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
            }
          }
          .width('100%')
          .layoutWeight(1)
        }
        .layoutWeight(1)
        .height('100%')
        .margin({ left: dayIdx === 1 ? '5vp' : '0vp', right: dayIdx === 0 ? '5vp' : '0vp' })
        // 列间竖直分隔线 — onSurfaceVariant 叠 0x20 alpha 随主题 (Android:1454-1458)
        if (dayIdx === 0) {
          Divider()
            .vertical(true)
            .strokeWidth(1)
            .color(columnSeparatorHex(this.schemeOnSurfaceVariant(), this.minimal === 1))
        }
      }, (day: TwoDayItem) => `wtd-${JSON.stringify(day)}`)
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(VerticalAlign.Top)
  }
  // ═══ FIXED 窗口 (Android computeTwoDayWindows 卡面侧对应物) ═══

  /** 窗口闸 (Android TwoDayWidget.kt:48-50): 滚动开/学期外/无表 → 不裁窗 */
  private windowsActive(): boolean {
    return this.scrollEnabled === 0 && this.semesterStatus === 0 && this.hasTable === 1
      && this.parseDays().some((day: TwoDayItem): boolean => day.courses.length > 0);
  }

  /** 每列窗口 — 今天列 TIME_WINDOW / 其他列 HEAD (Android:167-169); 记忆化同分钟零成本 */
  private twoDayWindowCol(day: TwoDayItem, colIdx: number): WindowResult {
    const now = new Date();
    const nowMin: number = now.getHours() * 60 + now.getMinutes();
    const key: string = colIdx + '|' + this.daysJson + '|' + this.colH + '|' + this.scrollEnabled + '|' + (day.isToday ? 1 : 0) + '|' + nowMin + '|' + this.showCapsule;
    const hit = this.winMemo.get(key);
    if (hit !== undefined) {
      return hit;
    }
    const entries = this.twoDayEntries(day);
    const r = new WindowResult();
    if (this.scrollEnabled === 1 || this.semesterStatus !== 0 || entries.length === 0) {
      // 滚动开 / 学期外 / 无课列 → 全量行 + 计数 0 (Android wins=null 同档)
      r.visible = entries;
      this.winMemo.set(key, r);
      return r;
    }
    const result = fixedWindow(entries, this.colH,
      day.isToday ? WindowMode.TIME_WINDOW : WindowMode.HEAD,
      nowMin, TWODAY_ROW_GAP_VP, this.showCapsule === 1 ? FOOTER_H_DP : 0);
    this.winMemo.set(key, result);
    return result;
  }
  /** 窗内行 — 与 Android renderTwoDayRegular 同款 weekLaneRows 行 (单课行 / 分栏行) */
  private colRows(day: TwoDayItem, colIdx: number): TwoDayRowItem[] {
    const win = this.twoDayWindowCol(day, colIdx);
    const byId: Map<number, TwoDayCourseItem> = new Map();
    for (const c of day.courses) {
      byId.set(c.id, c);
    }
    const byFirst: Map<number, TwoDayRowJson> = new Map();
    for (const r of day.rows) {
      if (r.ids.length > 0) {
        byFirst.set(r.ids[0], r);
      }
    }
    const out: TwoDayRowItem[] = [];
    for (const entry of win.visible) {
      if (entry.ids.length === 0) {
        continue;
      }
      const row: TwoDayRowJson | undefined = byFirst.get(entry.ids[0]);
      if (row === undefined) {
        continue;
      }
      const item = new TwoDayRowItem();
      item.key = entry.ids[0];
      item.laneCount = row.laneCount;
      for (let i = 0; i < row.ids.length; i++) {
        const course: TwoDayCourseItem | undefined = byId.get(row.ids[i]);
        if (course !== undefined) {
          item.courses.push(course);
          item.lanes.push(row.laneCount > 1 ? row.lanes[i] : 0);
        }
      }
      if (item.courses.length > 0) {
        out.push(item);
      }
    }
    return out;
  }

  /** 行窗口条目 — 行高不含行距 (行距由 window 的 gapVp 统一计: N 行 N−1 个间隔,
   *  Android computeTwoDayWindows heightOf 36/堆叠公式 + gapDp=6 同口径);
   *  分钟 = winTime 真实时间 (displayMode 无关, Android courseStartEndMin) */
  private twoDayEntries(day: TwoDayItem): WindowEntry[] {
    const byId: Map<number, TwoDayCourseItem> = new Map();
    for (const c of day.courses) {
      byId.set(c.id, c);
    }
    const out: WindowEntry[] = [];
    for (const row of day.rows) {
      const entry = new WindowEntry();
      entry.ids = row.ids.slice();
      const stacks: number[] = [];
      for (let li = 0; li < row.laneCount; li++) {
        stacks.push(0);
      }
      let startMin: number = -1;
      let endMin: number = -1;
      for (let i = 0; i < row.ids.length; i++) {
        const lane: number = row.laneCount > 1 ? row.lanes[i] : 0;
        stacks[lane] = stacks[lane] + 1;
        const course: TwoDayCourseItem | undefined = byId.get(row.ids[i]);
        const clock: string = course !== undefined
          ? ((course.winTime !== undefined && course.winTime !== '') ? course.winTime : course.timeStr)
          : '';
        const mins: number[] | null = course !== undefined ? parseClockRange(clock) : null;
        if (mins !== null) {
          if (startMin < 0 || mins[0] < startMin) {
            startMin = mins[0];
          }
          if (endMin < 0 || mins[1] > endMin) {
            endMin = mins[1];
          }
        }
      }
      let maxStack: number = 1;
      for (const n of stacks) {
        if (n > maxStack) {
          maxStack = n;
        }
      }
      entry.heightVp = row.laneCount > 1
        ? maxStack * TWODAY_ITEM_VP + (maxStack - 1) * TWODAY_STACK_GAP_VP
        : TWODAY_ITEM_VP;
      entry.startMin = startMin;
      entry.endMin = endMin;
      out.push(entry);
    }
    return out;
  }

  private singleRowsOf(courses: TwoDayCourseItem[]): TwoDayRowJson[] {
    const out: TwoDayRowJson[] = [];
    for (const c of courses) {
      out.push({ ids: [c.id], lanes: [0], laneCount: 1 });
    }
    return out;
  }

  private laneIndexes(laneCount: number): number[] {
    const out: number[] = [];
    for (let li = 0; li < laneCount; li++) {
      out.push(li);
    }
    return out;
  }

  private laneCourses(row: TwoDayRowItem, lane: number): TwoDayCourseItem[] {
    const out: TwoDayCourseItem[] = [];
    for (let i = 0; i < row.courses.length; i++) {
      if (row.lanes[i] === lane) {
        out.push(row.courses[i]);
      }
    }
    return out;
  }

  @Builder TwoDayCourseBlock(course: TwoDayCourseItem, dayOfWeek: number, marginTopVp: string) {
    Stack({ alignContent: Alignment.Start }) {
      Row() {
        Column() {
          Text(displayNameOf(course.courseName, course.alias, this.useAlias === 1))
            .fontSize(this.twoDayNameFontVp())
            .fontWeight(FontWeight.Bold)
            .fontColor(this.courseTextColor(course.bgColor))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .shadow(this.minimal === 1
              ? { radius: MINIMAL_SHADOW_RADIUS, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
              : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
          Text(course.timeStr + (course.room ? ` · ${course.room}` : ''))
            .fontSize(`${this.twoDayNameFontNum() - 2}fp`)
            .fontColor(this.courseTextColor(course.bgColor))
            .maxLines(1)
            .shadow(this.minimal === 1
              ? { radius: MINIMAL_SHADOW_RADIUS, color: MINIMAL_SHADOW_COLOR, offsetX: 0, offsetY: 1 }
              : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .padding({ left: this.courseMarker === 1 ? '8vp' : '3vp', right: '3vp' })
      .alignItems(VerticalAlign.Center)
      if (this.courseMarker === 1) {
        Column()
          .width('3vp')
          .height(`${markerHeightVp(TWODAY_ITEM_VP)}vp`)
          .backgroundColor(course.bgColor)
          .borderRadius('1vp')
      }
    }
    .width('100%')
    .height(`${TWODAY_ITEM_VP}vp`)
    .backgroundColor(courseBlockBg(course.bgColor, this.courseMarker === 1,
      fillAlphaFromPayload(this.courseFillAlpha), false))
    .borderRadius('8vp')
    .margin({ top: marginTopVp })
    .onClick(() => {
      postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
    })
  }

  @Builder TwoDayConfigureFooter() {
    Column()
      .width('100%')
      .height(`${FOOTER_H_DP}vp`)
      .onClick((): void => { postWidgetConfigureRouter(this, this.formId); });
  }

  /** ALL_DONE 列 (Android statusByCol) — 仅今天列可能出现 */
  private allDoneCol(day: TwoDayItem, colIdx: number): boolean {
    return day.isToday ? this.twoDayWindowCol(day, colIdx).status === WindowStatus.ALL_DONE : false;
  }

  /** 冲突行总高 — Android laneRowTotalH = maxStack*36 + (maxStack-1)*3 */
  private twoDayLaneRowHeightVp(row: TwoDayRowItem): number {
    let maxStack: number = 1;
    for (let lane = 0; lane < row.laneCount; lane++) {
      maxStack = Math.max(maxStack, this.laneCourses(row, lane).length);
    }
    return maxStack * TWODAY_ITEM_VP + (maxStack - 1) * TWODAY_STACK_GAP_VP;
  }

  /** 课程名字号 — Android renderTwoDayRegular:1513/1534: 单课行 10sp, 冲突栏内 9sp (meta = name - 2);
   * 只看窗内行 */
  private twoDayNameFontNum(): number {
    const days: TwoDayItem[] = this.parseDays();
    for (let colIdx = 0; colIdx < days.length; colIdx++) {
      for (const row of this.colRows(days[colIdx], colIdx)) {
        if (row.laneCount > 1) { return 9; }
      }
    }
    return 10;
  }

  private twoDayNameFontVp(): string {
    return `${this.twoDayNameFontNum()}fp`;
  }
  /** 「+N」胶囊计数 — 窗尾之后隐藏课程数 (Android footerTexts) */
  private hiddenCol(day: TwoDayItem, colIdx: number): number {
    return this.twoDayWindowCol(day, colIdx).hiddenAheadCourses;
  }

  private parseDays(): TwoDayItem[] {
    try {
      const arr: TwoDayJson[] = JSON.parse(this.daysJson) as TwoDayJson[];
      return arr.map((d: TwoDayJson): TwoDayItem => ({
        title: d.title,
        dayLabel: d.dayLabel,
        isToday: d.isToday === 1,
        isTomorrow: d.isTomorrow === 1,
        dayOfWeek: d.dayOfWeek,
        courses: d.courses,
        rows: d.rows !== undefined ? d.rows : this.singleRowsOf(d.courses)
      }));
    } catch (e) {
      console.error('WidgetCards: TwoDayCard parseDays failed', e);
      return [];
    }
  }

  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { console.error('WidgetCards: parseScheme failed', e); return {}; }
  }

  private schemeBg(): string { return this.parseScheme()['bg'] || '#FDFCFF'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
  private schemeSurfaceVariant(): string { return this.parseScheme()['surfaceVariant'] || '#E7E0EC'; }

  /** 课程块文字色 — 按底色亮度自适应 (对齐 Android CourseColorUtil.textColorOn) */
  private courseTextColor(bg: string): string {
    return courseTextColorFor(bg, this.courseMarker === 1, this.minimal === 1,
      this.isDark === 1, this.schemeOnSurface());
  }
}

// ═══════════════════════════════════════════════════════
// Interfaces
// ═══════════════════════════════════════════════════════

interface CourseCardJson {
  id: number; courseName: string; room: string; timeStr: string; bgColor: string;
  day: number; startNode: number; alias: string;
  grey?: number;
  winTime?: string;
}
interface WeekListDayJson { dayOfWeek: number; dayLabel: string; isToday: number; courseCount: number; countText?: string; coursesJson: string; grey?: number; }
interface TwoDayJson {
  title: string; dayLabel: string; isToday: number; isTomorrow: number;
  dayOfWeek: number; courses: TwoDayCourseItem[]; rows?: TwoDayRowJson[];
}
interface TwoDayRowJson { ids: number[]; lanes: number[]; laneCount: number; }

class CourseCardData {
  grey: number = 0;
  id: number = 0;
  courseName: string = '';
  alias: string = '';
  timeStr: string = '';
  winTime: string = '';
  bgColor: string = '';
  metaText: string = '';
  day: number = 0;
  startNode: number = 0;
}
class TodayLaneRow {
  key: string = '';
  courses: CourseCardData[] = [];
  lanes: number[] = [];
  laneCount: number = 1;
}
class WeekListCourseItem {
  id: number = 0;
  courseName: string = '';
  alias: string = '';
  room: string = '';
  startNode: number = 0;
  step: number = 0;
  bgColor: string = '';
  day: number = 0;
  grey: number = 0;
}
class WeekListDayItem {
  dayOfWeek: number = 0;
  dayLabel: string = '';
  isToday: boolean = false;
  courseCount: number = 0;
  /** 「N 门」文案, 由提供方下发: 卡片渲染进程读不到提供方加载的字符串 */
  countText: string = '';
  courses: WeekListCourseItem[] = [];
  grey: boolean = false;
}
class TwoDayCourseItem {
  id: number = 0;
  courseName: string = '';
  alias: string = '';
  room: string = '';
  timeStr: string = '';
  winTime?: string;
  bgColor: string = '';
  day: number = 0;
  startNode: number = 0;
}
class TwoDayItem {
  title: string = '';
  dayLabel: string = '';
  isToday: boolean = false;
  isTomorrow: boolean = false;
  dayOfWeek: number = 0;
  courses: TwoDayCourseItem[] = [];
  rows: TwoDayRowJson[] = [];
}
class TwoDayRowItem {
  key: number = 0;
  laneCount: number = 1;
  courses: TwoDayCourseItem[] = [];
  lanes: number[] = [];
}

interface WeekGridDayItem {
  dow: number; isToday: number; dayName: string; dateStr: string;
  courseCount: number; courses: WeekGridCourseItem[];
}
interface WeekGridCourseItem {
  id: number; courseName: string; alias: string; room: string; startNode: number; step: number;
  bgColor: string; isDarkOn: number; laneStart?: number; laneW?: number;
  grey?: number;
}
interface WeekGridCardItem {
  id: number; courseName: string; alias: string; startNode: number; step: number;
  cardHeight: number; topOffset: number; bgColor: string; isDarkOn: boolean;
  laneStart: number; laneW: number;
  room: string; grey: number;
}
interface WeekGridSlotItem { node: number; start: string; period: number; }
interface WeekGridLineItem { x: number; y: number; w: number; h: number; }

// ═══════════════════════════════════════════════════════════════════════
// WeekGridWideWidgetCard — 4x2 宽档专用脸 (Android WeekGridWideRenderer 移植)
// 双排布由 form 名固定 (对齐 Android 双 receiver):
//   wideMode=1 VERTICAL   — 7 天横排 + 左侧节次号列, 时间窗滚到当前节
//   wideMode=2 HORIZONTAL — 今日起 3 天纵排 + 顶部节次表头(号+起止时刻), 日期标签列
// ═══════════════════════════════════════════════════════════════════════
export const WIDE_MODE_VERTICAL: number = 1;
export const WIDE_MODE_HORIZONTAL: number = 2;

interface WideDayItem {
  dow: number; dayName: string; dateStr: string; isToday: number; isGrey: number;
  courses: WideCourseItem[];
}
interface WideCourseItem {
  id: number; courseName: string; alias: string; room: string; bgColor: string;
  startSpan: number; spanLen: number; laneStart: number; laneW: number; grey: number;
}
interface WidePeriodItem { node: number; startMinute: number; endMinute: number; hasTime: number; }
interface WideCardRect {
  x: number; y: number; w: number; h: number; name: string; room: string;
  bg: string; fg: string; grey: number; radius: number; inset: number; maxLines: number;
}
interface WideLineItem { x: number; y: number; w: number; h: number; }

@Component
export struct WeekGridWideWidgetCard {
  @LocalStorageProp('loading') loading: number = 1;
  /** 本实例 formId — 由扩展进程随 FormBindingPayload 下发, 配置按钮经 router 拉起编辑页 */
  @LocalStorageProp('formId') formId: string = '';
  @LocalStorageProp('hasTable') hasTable: number = 0;
  @LocalStorageProp('isDark') isDark: number = 0;
  @LocalStorageProp('schemeJson') schemeJson: string = '{}';
  @LocalStorageProp('daysJson') daysJson: string = '[]';
  @LocalStorageProp('periodsJson') periodsJson: string = '[]';
  @LocalStorageProp('wideMode') wideMode: number = 1;
  /** 学期状态 (0 学期内, 1 未开学, 2 已结课) */
  @LocalStorageProp('semesterStatus') semesterStatus: number = 0;
  @LocalStorageProp('labelSide') labelSide: number = 1;
  @LocalStorageProp('showSeparators') showSeparators: number = 0;
  @LocalStorageProp('wDp') wDp: number = 640;
  @LocalStorageProp('hDp') hDp: number = 140;
  @State cardW: number = 0;
  @State cardH: number = 0;
  @LocalStorageProp('useAlias') useAlias: number = 0;
  @LocalStorageProp('colorless') colorless: number = 0;
  /** 删除线样式 — 1 = 灰显课名画删除线 (对齐 Android getHolidayStyle==strikethrough) */
  @LocalStorageProp('strike') strike: number = 0;
  /** 宽网格日期恒显示；保留 payload 键以兼容已发布的卡片存储。 */
  @LocalStorageProp('showDate') showDate: number = 1;

  private parseDays(): WideDayItem[] {
    try { return JSON.parse(this.daysJson) as WideDayItem[]; } catch (e) { return []; }
  }
  /** 学期外且展示的几天都没课 → 文字提示; 开学前的预习课仍画网格 */
  private semesterOutEmpty(): boolean {
    return this.semesterStatus !== 0
      && this.parseDays().every((d: WideDayItem): boolean => d.courses.length === 0);
  }
  /** 学期内展示的几天都没课 → 网格照画, 中央说明没有课程 (Android emptyMessageRes) */
  private shownDaysEmpty(): boolean {
    return this.semesterStatus === 0
      && this.parseDays().every((d: WideDayItem): boolean => d.courses.length === 0);
  }
  /** 宽网格日期标签恒显示。 */
  private dayDateLabel(d: WideDayItem): string { return d.dateStr; }
  private periodsSorted(): WidePeriodItem[] {
    try {
      const arr: WidePeriodItem[] = JSON.parse(this.periodsJson) as WidePeriodItem[];
      return arr.slice().sort((a: WidePeriodItem, b: WidePeriodItem): number => a.node - b.node);
    } catch (e) { return []; }
  }
  private parseScheme(): Record<string, string> {
    try { return JSON.parse(this.schemeJson); } catch (e) { return {}; }
  }
  private schemeBg(): string { return this.parseScheme()['bg'] || '#FDFCFF'; }
  private schemePrimary(): string { return this.parseScheme()['primary'] || '#6750A4'; }
  private schemeOnSurface(): string { return this.parseScheme()['onSurface'] || '#1C1B1F'; }
  private schemeOnSurfaceVariant(): string { return this.parseScheme()['onSurfaceVariant'] || '#79747E'; }
  private schemeSurfaceVariant(): string { return this.parseScheme()['surfaceVariant'] || '#E7E0EC'; }
  /** 亮度文字色 — 对齐 Android renderBitmap: lum<145 白, 否则 #1D1B20 */
  private fgOf(hex: string): string {
    const body: string = hex.startsWith('#') ? hex.substring(1) : hex;
    const rgb: string = body.length === 8 ? body.substring(2) : body;
    const r: number = parseInt(rgb.substring(0, 2), 16);
    const g: number = parseInt(rgb.substring(2, 4), 16);
    const b: number = parseInt(rgb.substring(4, 6), 16);
    const lum: number = r * 0.299 + g * 0.587 + b * 0.114;
    return lum < 145 ? '#FFFFFF' : '#1D1B20';
  }
  /** 表头今日列用主题强调色加粗, 透明档强调色与墨色相同时靠字重区分 */
  private dayHeaderColor(d: WideDayItem): string {
    return d.isToday === 1 ? this.schemePrimary() : this.schemeOnSurfaceVariant();
  }
  private dayHeaderWeight(d: WideDayItem): FontWeight {
    return d.isToday === 1 ? FontWeight.Bold : FontWeight.Normal;
  }
  private vertical(): boolean { return this.wideMode === WIDE_MODE_VERTICAL; }
  private labelW(): number { return this.vertical() ? 22 : 34; }
  private headerH(): number { return this.vertical() ? 24 : 34; }
  private leftLabels(): boolean { return this.vertical() || this.labelSide === 1; }
  private bodyL(): number { return 6 + (this.leftLabels() ? this.labelW() : 0); }
  private bodyT(): number { return 6 + this.headerH(); }
  /** 卡面实测尺寸优先; 还没量到时用下发的典型值 */
  private faceW(): number { return this.cardW > 0 ? this.cardW : this.wDp; }
  private faceH(): number { return this.cardH > 0 ? this.cardH : this.hDp; }
  private bodyR(): number { return Math.max(this.faceW() - 6 - (this.leftLabels() ? 0 : this.labelW()), 6 + this.labelW() + 1); }
  private bodyB(): number { return Math.max(this.faceH() - 6, 6 + this.headerH() + 1); }
  private bodyW(): number { return this.bodyR() - this.bodyL(); }
  private bodyH(): number { return this.bodyB() - this.bodyT(); }
  private nowMinute(): number { const d: Date = new Date(); return d.getHours() * 60 + d.getMinutes(); }
  /** 窗口容量 — 对齐 Android capacity: floor((hDp-12)/(36*fontScale)), ArkUI fp 自动缩放故 fontScale=1 */
  private capacity(): number { return Math.max(Math.floor((this.faceH() - 12 - this.headerH()) / 36), 4); }
  private winCount(): number {
    const ps: WidePeriodItem[] = this.periodsSorted();
    if (ps.length === 0) { return 0; }
    // 横排 — Android WeekGridWideRenderer.layout: PeriodWindow(0, periods.size) 全节次不滚窗
    if (!this.vertical()) { return ps.length; }
    return Math.min(Math.max(this.capacity(), 4), ps.length);
  }
  /** 已结束的头部节次数 (takeWhile end<=now), 不越过 len-count — 对齐 visiblePeriods */
  private winStartIdx(): number {
    const ps: WidePeriodItem[] = this.periodsSorted();
    // 横排全节次窗恒从 0 起 — Android PeriodWindow(0, periods.size)
    if (!this.vertical()) { return 0; }
    let finished: number = 0;
    for (const p of ps) {
      if (p.hasTime === 1 && this.nowMinute() >= p.endMinute) { finished++; } else { break; }
    }
    return Math.min(finished, Math.max(ps.length - this.winCount(), 0));
  }
  private periodExtent(): number {
    const wc: number = this.winCount();
    const extent: number = this.vertical() ? this.bodyH() : this.bodyW();
    return extent / Math.max(wc, 1);
  }
  private dayExtent(): number {
    const days: WideDayItem[] = this.parseDays();
    const extent: number = this.vertical() ? this.bodyW() : this.bodyH();
    return extent / Math.max(days.length, 1);
  }
  /** 卡片内缩 — 对齐 Android layoutText: min(3dp, w*0.08, h*0.08) */
  private cardInset(w: number, h: number): number {
    return Math.min(3, Math.min(w * 0.08, h * 0.08));
  }
  /** 标题最大行数 — 标题区 = 内区 * (有教室? 0.64 : 1), 行高 15vp */
  private titleMaxLines(h: number, hasRoom: boolean): number {
    const innerH: number = h - 2 * this.cardInset(10, h);
    const areaH: number = innerH * (hasRoom ? 0.64 : 1);
    return Math.max(Math.floor(areaH / 15), 1);
  }
  /** 底色不透明度表 — Android paint.alpha: colorless 灰153/常255; 彩色 灰120/常220 */
  private cardOpacity(grey: number): number {
    if (this.colorless === 1) { return grey === 1 ? 153 / 255 : 1.0; }
    return grey === 1 ? 120 / 255 : 220 / 255;
  }
  /** 渲染项列表 — 对齐 Android layout() 卡片矩形: 窗口交集 + 栏位分数 + 1vp 内缩 */
  private cardRects(): WideCardRect[] {
    const out: WideCardRect[] = [];
    const days: WideDayItem[] = this.parseDays();
    const ps: WidePeriodItem[] = this.periodsSorted();
    if (ps.length === 0) { return out; }
    const ws: number = this.winStartIdx();
    const wc: number = this.winCount();
    if (wc === 0) { return out; }
    const dExt: number = this.dayExtent();
    const pExt: number = this.periodExtent();
    const bL: number = this.bodyL(); const bT: number = this.bodyT();
    days.forEach((day: WideDayItem, i: number) => {
      for (const c of day.courses) {
        const start: number = Math.max(c.startSpan, ws) - ws;
        const finish: number = Math.min(c.startSpan + c.spanLen, ws + wc) - ws;
        if (finish <= start) { continue; }
        const dayStart: number = i + c.laneStart;
        const dayEnd: number = dayStart + c.laneW;
        let x: number; let y: number; let w: number; let h: number;
        if (this.vertical()) {
          x = bL + dayStart * dExt; y = bT + start * pExt;
          w = c.laneW * dExt; h = (finish - start) * pExt;
        } else {
          x = bL + start * pExt; y = bT + dayStart * dExt;
          w = (finish - start) * pExt; h = c.laneW * dExt;
        }
        x += 1; y += 1; w -= 2; h -= 2;
        if (w <= 0 || h <= 0) { continue; }
        // 文字内缩按全卡尺寸算 — Android layoutText 先 inset 再量字; 卡片背景无内缩
        const ins: number = this.cardInset(w, h);
        const it: WideCardRect = {
          x: x, y: y, w: w, h: h,
          name: displayNameOf(c.courseName, c.alias, this.useAlias === 1),
          room: c.room, bg: c.bgColor, fg: this.fgOf(c.bgColor), grey: c.grey,
          radius: Math.min(6, h / 4), inset: ins,
          maxLines: this.titleMaxLines(h, c.room.length > 0),
        };
        out.push(it);
      }
    });
    return out;
  }
  /** 分隔线 — showSeparators 开时画在日期轴分隔处, surfaceVariant 0.5vp */
  private sepLines(): WideLineItem[] {
    if (this.showSeparators !== 1) { return []; }
    const days: WideDayItem[] = this.parseDays();
    const bL: number = this.bodyL(); const bT: number = this.bodyT();
    const bW: number = this.bodyW(); const bH: number = this.bodyH();
    const dExt: number = this.dayExtent();
    const out: WideLineItem[] = [];
    for (let i = 1; i < days.length; i++) {
      if (this.vertical()) {
        out.push({ x: bL + i * dExt, y: bT, w: 0.5, h: bH });
      } else {
        out.push({ x: bL, y: bT + i * dExt, w: bW, h: 0.5 });
      }
    }
    return out;
  }
  /** 窗口内节次 — periodsSorted 切窗 */
  private windowPeriods(): WidePeriodItem[] {
    const ps: WidePeriodItem[] = this.periodsSorted();
    const ws: number = this.winStartIdx();
    const wc: number = this.winCount();
    return ps.slice(ws, ws + wc);
  }
  private minuteStr(m: number): string {
    const hh: number = Math.floor(m / 60);
    const mm: number = m % 60;
    const p = (n: number): string => (n < 10 ? '0' : '') + n;
    return p(hh) + ':' + p(mm);
  }

  build() {
    Stack() {
      if (this.loading) {
        LoadingProgress()
          .width('32vp').height('32vp')
          .color(this.schemePrimary())
      } else if (!this.hasTable) {
        Text($r('app.string.widget_create_schedule'))
          .fontSize('12fp')
          .fontColor(this.schemeOnSurface())
      } else if (this.semesterOutEmpty()) {
        Column({ space: 4 }) {
          Text(this.semesterStatus === 1 ? $r('app.string.semester_not_started') : $r('app.string.semester_ended'))
            .fontSize('12fp')
            .fontWeight(FontWeight.Bold)
            .fontColor(this.schemeOnSurface())
          Text($r('app.string.today_semester_out_hint'))
            .fontSize('11fp')
            .fontColor(this.schemeOnSurfaceVariant())
        }
      } else {
        ForEach(this.sepLines(), (l: WideLineItem) => {
          Column()
            .width(`${l.w}vp`).height(`${l.h}vp`)
            .backgroundColor(this.schemeSurfaceVariant())
            .position({ x: `${l.x}vp`, y: `${l.y}vp` })
        }, (l: WideLineItem) => `wsl-${JSON.stringify(l)}`)
        ForEach(this.cardRects(), (c: WideCardRect) => {
          Column() {
            Column() {
              Text(c.name)
                .maxFontSize('11fp')
                .minFontSize('4fp')
                .maxLines(c.maxLines)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontColor(c.fg)
                .decoration({ type: (c.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
            }
            .layoutWeight(1).width('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            if (c.room !== '') {
              Text(c.room)
                .fontSize('8fp').maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontColor(c.fg)
                .decoration({ type: (c.grey === 1 && this.strike === 1) ? TextDecorationType.LineThrough : TextDecorationType.None })
            }
          }
          .width(`${c.w}vp`).height(`${c.h}vp`)
          .padding(`${c.inset}vp`)
          .backgroundColor(c.bg)
          .borderRadius(`${c.radius}vp`)
          .opacity(this.cardOpacity(c.grey))
          .position({ x: `${c.x}vp`, y: `${c.y}vp` })
        }, (c: WideCardRect) => `wcr-${JSON.stringify(c)}`)
        if (this.vertical()) {
          Column() {
            ForEach(this.windowPeriods(), (p: WidePeriodItem) => {
              Row() {
                Text(`${p.node}`)
                  .fontSize('9fp')
                  .fontColor(this.schemeOnSurfaceVariant())
              }
              .width('100%')
              .height(`${this.periodExtent()}vp`)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
            }, (p: WidePeriodItem) => `wvp-${JSON.stringify(p)}`)
          }
          .width(`${this.bodyL()}vp`)
          .height(`${this.bodyH()}vp`)
          .position({ x: 0, y: `${this.bodyT()}vp` })
          // 竖排各列是周一到周日, 顶部补星期与日期表头
          Row() {
            ForEach(this.parseDays(), (d: WideDayItem) => {
              Column() {
                Text(d.dayName)
                  .fontSize('9fp')
                  .maxLines(1)
                  .fontColor(this.dayHeaderColor(d))
                  .fontWeight(this.dayHeaderWeight(d))
                if (this.dayDateLabel(d) !== '') {
                  Text(this.dayDateLabel(d))
                  .fontSize('8fp')
                  .maxLines(1)
                  .fontColor(this.dayHeaderColor(d))
                  .fontWeight(this.dayHeaderWeight(d))
                }
              }
              .width(`${this.dayExtent()}vp`)
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }, (d: WideDayItem) => `wvd-${JSON.stringify(d)}`)
          }
          .width(`${this.bodyW()}vp`)
          .height(`${this.headerH()}vp`)
          .position({ x: `${this.bodyL()}vp`, y: 6 })
        } else {
          Row() {
            ForEach(this.windowPeriods(), (p: WidePeriodItem) => {
              Column() {
                Text(`${p.node}`)
                  .fontSize('9fp')
                  .fontColor(this.schemeOnSurfaceVariant())
                if (p.hasTime === 1) {
                  Text(this.minuteStr(p.startMinute))
                  .fontSize(`${Math.min(7, this.periodExtent() / 3.3)}fp`)
                  .fontColor(this.schemeOnSurfaceVariant())
                  Text(this.minuteStr(p.endMinute))
                  .fontSize(`${Math.min(7, this.periodExtent() / 3.3)}fp`)
                  .fontColor(this.schemeOnSurfaceVariant())
                }
              }
              .width(`${this.periodExtent()}vp`)
              .height('100%')
              .justifyContent(FlexAlign.Start)
              .alignItems(HorizontalAlign.Center)
            }, (p: WidePeriodItem) => `whp-${JSON.stringify(p)}`)
          }
          .width(`${this.bodyW()}vp`)
          .height(`${this.headerH()}vp`)
          .position({ x: `${this.bodyL()}vp`, y: 6 })
          .clip(true)
        }
        if (!this.vertical()) {
          Column() {
            ForEach(this.parseDays(), (d: WideDayItem) => {
              Column() {
                Text(d.dayName)
                  .fontSize('9fp')
                  .fontColor(this.dayHeaderColor(d))
                  .fontWeight(this.dayHeaderWeight(d))
                if (this.dayDateLabel(d) !== '') {
                  Text(this.dayDateLabel(d))
                  .fontSize('8fp')
                  .fontColor(this.dayHeaderColor(d))
                  .fontWeight(this.dayHeaderWeight(d))
                }
              }
              .width('100%')
              .height(`${this.dayExtent()}vp`)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }, (d: WideDayItem) => `whd-${JSON.stringify(d)}`)
          }
          .width(`${this.labelW()}vp`)
          .height(`${this.bodyH()}vp`)
          .position({ x: `${this.leftLabels() ? 0 : this.bodyR()}vp`, y: `${this.bodyT()}vp` })
        }
        if (this.shownDaysEmpty()) {
          Text(this.vertical() ? $r('app.string.widget_week_no_course') : $r('app.string.widget_wide_grid_no_course'))
            .fontSize('12fp')
            .fontColor(this.schemeOnSurface())
        }
      }
    }
    .width('100%').height('100%')
    .backgroundColor(this.schemeBg())
    .borderRadius('16vp')
    .clip(true)
    .onSizeChange((oldSize: SizeOptions, newSize: SizeOptions) => {
      this.cardW = newSize.width as number;
      this.cardH = newSize.height as number;
    })
    .onClick(() => {
      postCardRoute(this, CARD_TARGET_TODAY, -1, 0, 0);
    })
  }
}

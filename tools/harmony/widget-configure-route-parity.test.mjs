import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
// 工作树不在主检出旁边时, 用 SLEEPY_ANDROID_ROOT 指定安卓仓 (与 check-*.mjs 同名变量)
const androidRoot = process.env.SLEEPY_ANDROID_ROOT
  ? new URL(`file://${process.env.SLEEPY_ANDROID_ROOT.replace(/\/?$/, '/')}`)
  : new URL('../../../../../sleepy/', import.meta.url);
const harmony = (path) => readFileSync(new URL(path, harmonyRoot), 'utf8');
const android = (path) => execFileSync('git', [
  '-C', androidRoot.pathname, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:${path}`,
], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const cardDeepLink = harmony('entry/src/main/ets/entryability/CardDeepLink.ets');
const mainPage = harmony('entry/src/main/ets/pages/MainPage.ets');
const scheduleWidget = harmony('entry/src/main/ets/widgets/WidgetPublisher.ets');
const widgetCards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
const widgetEdit = harmony('entry/src/main/ets/pages/WidgetEditPage.ets');
const androidTwoDay = android('app/src/main/java/com/lingion/sleepy/widget/TwoDayWidget.kt');
const androidToday = android('app/src/main/java/com/lingion/sleepy/widget/TodayWidget.kt');

test('Android TwoDay footer opens WidgetConfigureActivity with the instance id', () => {
  assert.match(androidTwoDay, /TodayWidgetReceiver\.footerConfigurePi\(context, widgetId\)/);
  assert.match(androidToday, /internal fun footerConfigurePi\(context: Context, widgetId: Int\): PendingIntent/);
  assert.match(androidToday, /Intent\(context, WidgetConfigureActivity::class\.java\)/);
});

test('configure deep-link target literal matches the card-side constant', () => {
  assert.match(cardDeepLink, /export const DEEP_LINK_TARGET_WIDGET_CONFIGURE: string = 'widgetConfigure';/);
  assert.match(widgetCards, /export const WIDGET_CONFIGURE: string = 'widgetConfigure';/);
});

// 配置跳转必须走跨进程通道。AppStorage 只在同一进程内共享, FormExtensionAbility 与主进程
// 是两个进程 (SDK 文档 arkt-appstorage: 「UIAbility和UIExtensionAbility是两个进程, 所以在
// UIExtensionAbility中不共享主进程的AppStorage」), 所以 formId 只能经 want.parameters 传递,
// 由 CardDeepLink.readDeepLink 解析。扩展进程里也没有 startAbility —— FormExtensionContext
// 只继承 ExtensionContext (仅 currentHapModuleInfo / config / extensionAbilityInfo),
// 旧实现用 abilityDelegatorRegistry.getAbilityDelegator().startAbility 拉起页面,
// 而 getAbilityDelegator() 仅在测试工具托管下非空, 生产环境必抛 TypeError。
test('configure taps carry the formId over want.parameters, never over AppStorage or a delegator', () => {
  assert.match(cardDeepLink, /const widgetFormId: string = String\(map\['widgetFormId'\] \?\? map\[FORM_IDENTITY_KEY\] \?\? ''\);/);
  // formId 由扩展进程下发到卡片, 卡片再放进 router params。
  assert.match(widgetCards, /@LocalStorageProp\('formId'\) formId: string = '';/);
  assert.match(widgetCards, /params\.widgetFormId = formId;/);
  assert.match(scheduleWidget, /formId: string = '';/);
  assert.match(scheduleWidget, /payload\.formId=formId;|bindingPayload\.formId=formId;/);
  assert.doesNotMatch(scheduleWidget, /abilityDelegatorRegistry\.getAbilityDelegator\(\)\.startAbility/);
  assert.doesNotMatch(scheduleWidget, /AppStorage\.setOrCreate<string>\('widgetConfigureFormId'/);
});

test('deep-link channel carries widgetFormId end to end', () => {
  assert.match(cardDeepLink, /widgetFormId: string = '';/);
  assert.match(cardDeepLink, /const widgetFormId: string = String\(map\['widgetFormId'\] \?\? map\[FORM_IDENTITY_KEY\] \?\? ''\);/);
  assert.match(cardDeepLink, /agendaDate,\s*widgetFormId\);/);
});

test('MainPage routes configure deep links to WidgetEditPage before course handling', () => {
  const handler = mainPage.slice(mainPage.indexOf('private handleDeepLink(payload: DeepLinkPayload)'), mainPage.indexOf('private openDailyAgenda'));
  const configureAt = handler.indexOf('DEEP_LINK_TARGET_WIDGET_CONFIGURE');
  const courseAt = handler.indexOf('payload.courseId > 0');
  assert.ok(configureAt >= 0 && courseAt >= 0 && configureAt < courseAt);
  assert.match(mainPage, /private openWidgetConfigure\(formId: string\): void \{\s*if \(!this\.pageShown\) \{\s*this\.pendingWidgetConfigureFormId = formId;/);
  assert.match(mainPage, /onPageShow\(\): void \{[\s\S]*?pendingWidgetConfigureFormId[\s\S]*?this\.pushWidgetConfigure\(formId\);/);
  assert.match(mainPage, /params\['formId'\] = formId;\s*this\.getUIContext\(\)\.getRouter\(\)\.pushUrl\(\{\s*url: 'pages\/WidgetEditPage',/);
});

test('WidgetEditPage consumes the routed formId parameter', () => {
  assert.match(widgetEdit, /this\.formId = params && params\.formId \? String\(params\.formId\) : '';/);
});

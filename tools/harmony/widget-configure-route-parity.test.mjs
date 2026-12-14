import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import test from 'node:test';

const harmonyRoot = new URL('../../', import.meta.url);
const androidRoot = new URL('../../../../../sleepy/', import.meta.url);
const harmony = (path) => readFileSync(new URL(path, harmonyRoot), 'utf8');
const android = (path) => execFileSync('git', [
  '-C', androidRoot.pathname, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:${path}`,
], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const cardDeepLink = harmony('entry/src/main/ets/entryability/CardDeepLink.ets');
const mainPage = harmony('entry/src/main/ets/pages/MainPage.ets');
const scheduleWidget = harmony('entry/src/main/ets/widgets/ScheduleWidget.ets');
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

test('card process forwards the formId through want.parameters on configure taps', () => {
  assert.match(scheduleWidget, /if \(parsed\.target === WIDGET_CONFIGURE\)[\s\S]*?want\.parameters = \{ target: parsed\.target, widgetFormId: formId \};/);
});

test('deep-link channel carries widgetFormId end to end', () => {
  assert.match(cardDeepLink, /widgetFormId: string = '';/);
  assert.match(cardDeepLink, /const widgetFormId: string = String\(map\['widgetFormId'\] \?\? ''\);/);
  assert.match(cardDeepLink, /agendaDate,\s*widgetFormId\);/);
});

test('MainPage routes configure deep links to WidgetEditPage before course handling', () => {
  const handler = mainPage.slice(mainPage.indexOf('private handleDeepLink(payload: DeepLinkPayload)'), mainPage.indexOf('private openDailyAgenda'));
  const configureAt = handler.indexOf('DEEP_LINK_TARGET_WIDGET_CONFIGURE');
  const courseAt = handler.indexOf('payload.courseId > 0');
  assert.ok(configureAt >= 0 && courseAt >= 0 && configureAt < courseAt);
  assert.match(mainPage, /private openWidgetConfigure\(formId: string\): void \{\s*if \(!this\.pageShown\) \{\s*this\.pendingWidgetConfigureFormId = formId;/);
  assert.match(mainPage, /onPageShow\(\): void \{[\s\S]*?pendingWidgetConfigureFormId[\s\S]*?this\.pushWidgetConfigure\(formId\);/);
  assert.match(mainPage, /params\['formId'\] = formId;\s*router\.pushUrl\(\{\s*url: 'pages\/WidgetEditPage',/);
});

test('WidgetEditPage consumes the routed formId parameter', () => {
  assert.match(widgetEdit, /this\.formId = params && params\.formId \? String\(params\.formId\) : '';/);
});

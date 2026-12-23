import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

/**
 * AGC 驳回项回归门禁。
 *
 * 1.1.0.1 (10102) 升级审核不通过的三条可提升项, 逐条锁定成契约:
 *   a) 卡片进程在渲染服务里取 context 必崩 → 今日卡标题/课程数改走 STR 注入
 *   b) 时段多选按钮选中态不更新 → ForEach 键必须带内容指纹, 不能只用 id
 *   c) 分享网页预览链接提示复制失败 → algName 必须是 GcmParamsSpec
 *
 * 这些断言读源码文本, 不依赖运行时; 违反即失败。
 */

const harmonyRoot = new URL('../../', import.meta.url);
const harmony = (path) => readFileSync(new URL(path, harmonyRoot), 'utf8');

const widgetCards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
const widgetData = harmony('entry/src/main/ets/widgets/WidgetData.ets');
const scheduleWidget = harmony('entry/src/main/ets/widgets/WidgetPublisher.ets');
const formAbility = harmony('entry/src/main/ets/widgets/ScheduleWidget.ets');
const addCourse = harmony('entry/src/main/ets/pages/AddCoursePage.ets');
const shareCodec = harmony('entry/src/main/ets/parser/SleepyShareLinkCodec.ets');

test('card process never reads resourceManager from a render-service context', () => {
  // com.ohos.formrenderservice 里 getContext(this) 是 undefined;
  // 旧包 hilog: @Component 'TodayWidgetCard' has error in update func:
  // Cannot read property resourceManager of undefined (3 份日志共 3774 次)。
  assert.doesNotMatch(widgetCards, /getContext\(this\)/);
  assert.doesNotMatch(widgetCards, /\.resourceManager/);
  // 资源模板由扩展进程 initStr(context) 落到 STR, 卡片侧只做纯字符串替换。
  assert.match(widgetData, /STR\.wc_today_day_title = rm\.getStringByNameSync\('wc_today_day_title'\);/);
  assert.match(widgetData, /STR\.course_count_format = rm\.getStringByNameSync\('course_count_format'\);/);
  assert.match(widgetCards, /import \{ todayDayTitle, courseCountText \} from '\.\/WidgetData';/);
  assert.match(widgetCards, /todayDayTitle\(this\.dayName\)/);
  assert.match(widgetCards, /courseCountText\(day\.courseCount\)/);
});

test('today nav and configure taps never fall back to AbilityDelegator', () => {
  // getAbilityDelegator() 仅在测试工具托管下非空, 生产扩展进程必抛 TypeError。
  assert.doesNotMatch(scheduleWidget, /abilityDelegatorRegistry/);
  // 扩展进程读偏好前必须先落定 context (onFormEvent 会经 handleTodayNav 读偏好)。
  const onFormEvent = formAbility.slice(
    formAbility.indexOf('onFormEvent(formId: string, message: string)'),
    formAbility.indexOf('onRemoveForm(formId: string)'));
  assert.match(onFormEvent, /GlobalAppPrefs\.init\(this\.context\);/);
  assert.match(onFormEvent, /initStr\(this\.context\);/);
});

test('meeting block list items read the live block by id instead of a captured clone', () => {
  // updateMeetingBlock 用 clone() 替换元素。列表项若捕获对象, 星期多选选中态永远不更新;
  // 若把内容放进键, 每次输入都会重建整张卡。只传编号、从 @State 现取才两头都对。
  const list = addCourse.slice(
    addCourse.indexOf('ForEach(this.meetingBlocks'),
    addCourse.indexOf('// Kotlin lines 356-379'));
  assert.match(list, /this\.MeetingBlockEditor\(\{ blockId: block\.id \}\)/);
  assert.match(list, /\(block: MeetingBlockDraft\) => `block-\$\{block\.id\}`/);
  assert.match(addCourse, /@State meetingBlocks: MeetingBlockDraft\[\]/);
  assert.match(addCourse, /private blockById\(id: number\)[\s\S]{0,120}this\.meetingBlocks\.find/);
  assert.match(addCourse, /this\.blockById\(\$\$\.blockId\)\.days\.includes\(di \+ 1\)/);
  assert.doesNotMatch(addCourse, /\$\$\.block\b(?!Id)/);
});

test('share link codec uses GcmParamsSpec, which is the only accepted algName', () => {
  // algName 是 ParamsSpec 的子类类型标签, 精确字符串比较; 'GCM' 会让 init 抛 401
  // "get napi paramsSpec failed", 即用户看到的「复制失败」。
  const hits = shareCodec.match(/algName: '([A-Za-z]+)'/g) ?? [];
  assert.ok(hits.length >= 2, 'encode and decode must both set algName');
  for (const hit of hits) {
    assert.equal(hit, "algName: 'GcmParamsSpec'");
  }
  // tag 由 doFinal(null) 单独产出, 不从 update 的密文尾部切。
  assert.match(shareCodec, /cipher\.doFinal\(null\)/);
});

test('configure route carries formId through want.parameters end to end', () => {
  // 跨进程通道: payload 下发 → 卡片 router params → CardDeepLink 解析 → 编辑页。
  assert.match(scheduleWidget, /formId: string = '';/);
  assert.match(widgetCards, /@LocalStorageProp\('formId'\) formId: string = '';/);
  assert.match(widgetCards, /params\.widgetFormId = formId;/);
  assert.match(widgetCards, /postWidgetConfigureRouter\(this, this\.formId\)/);
});

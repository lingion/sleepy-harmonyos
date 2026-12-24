import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const widgetSettings = readFileSync(new URL('../../entry/src/main/ets/pages/WidgetSettingsPage.ets', import.meta.url), 'utf8');
const widgetUpdater = readFileSync(new URL('../../entry/src/main/ets/widgets/WidgetUpdater.ets', import.meta.url), 'utf8');
const widgetCards = readFileSync(new URL('../../entry/src/main/ets/widgets/WidgetCards.ets', import.meta.url), 'utf8');
const scheduleWidget = readFileSync(new URL('../../entry/src/main/ets/widgets/WidgetPublisher.ets', import.meta.url), 'utf8');
const widgetEdit = readFileSync(new URL('../../entry/src/main/ets/pages/WidgetEditPage.ets', import.meta.url), 'utf8');
const widgetGallery = readFileSync(new URL('../../entry/src/main/ets/pages/WidgetGalleryPage.ets', import.meta.url), 'utf8');
const widePreview = readFileSync(new URL('../../entry/src/main/ets/widgets/WidgetWidePreview.ets', import.meta.url), 'utf8');

test('widget refresh success uses an anchored transient snackbar', () => {
  assert.match(widgetSettings, /showRefreshSnackbar\(getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.mine_refresh_widgets_done'\)\)\)/);
  assert.match(widgetSettings, /Stack\(\{\s*alignContent:\s*Alignment\.Bottom\s*\}\)/);
  assert.match(widgetSettings, /if \(this\.snackbarVisible\)/);
  assert.match(widgetSettings, /}, 4000\)/);
  assert.match(widgetSettings, /aboutToDisappear\(\): void/);
});

test('manual refresh propagates exhausted retries so success is never reported for a failed update', () => {
  assert.match(widgetUpdater, /if \(pending\.length > 0\) \{\s*throw new Error\(/);
  assert.match(widgetUpdater, /const raw = await formProvider\.getPublishedRunningFormInfos\(\);/);
  assert.match(widgetUpdater, /Array\.isArray\(raw\) \? raw : \[\]/);
  assert.doesNotMatch(widgetUpdater, /getFormsInfo failed[\s\S]*?return \[\]/);
  assert.doesNotMatch(widgetUpdater, /static async refreshAll\([^)]*\): Promise<void> \{\s*try \{/);
});

test('each reactive widget state property has exactly one declaration', () => {
  const todayCard = widgetCards.slice(widgetCards.indexOf('export struct TodayWidgetCard'), widgetCards.indexOf('export struct WeekListWidgetCard'));
  assert.equal(todayCard.match(/@LocalStorageProp\('todayTitle'\)/g)?.length, 1);
});

test('WeekView fixed-window geometry accounts for enabled separators', () => {
  // 记忆化键必须走当前脸 JSON（faceJson = daysJson / compactDaysJson 二选一），
  // 且把实测宽 cardW 纳入键 —— 「·小」档 150vp 升档后窗口预算必须重算。
  assert.match(widgetCards, /const key: string = day\.dayOfWeek \+ '\|' \+ this\.faceJson\(\) \+ '\|' \+ this\.colH \+ '\|' \+ this\.colW \+ '\|' \+ this\.scrollEnabled \+ '\|' \+ this\.showSeparator \+ '\|' \+ this\.cardW/);
  assert.match(widgetCards, /e\.heightVp = this\.estLines\([\s\S]*?\) \* WEEKVIEW_LINE_H_VP \+ \(this\.showSeparator === 1 \? 4 : 3\)/);
});

test('both column cards switch faces on the Android 150dp upgrade gate', () => {
  // Android renderWeekList / renderWeekView: variant == SMALL && wDp < 150f
  const listSeg = widgetCards.slice(widgetCards.indexOf('export struct WeekListWidgetCard'), widgetCards.indexOf('export struct WeekViewWidgetCard'));
  const viewSeg = widgetCards.slice(widgetCards.indexOf('export struct WeekViewWidgetCard'), widgetCards.indexOf('export struct WeekGridWidgetCard'));
  for (const seg of [listSeg, viewSeg]) {
    assert.match(seg, /private compactFace\(\): boolean \{\s*return this\.smallVariant === 1 && this\.cardW > 0 && this\.cardW < 150/);
    assert.match(seg, /@LocalStorageProp\('compactDaysJson'\)/);
    assert.match(seg, /ForEach\(this\.faceDays\(\)/);
    assert.match(seg, /this\.cardW = newSize\.width as number/);
  }
  // compact 脸不叠窗口但按 Android maxCoursesPerDay=5 封顶
  assert.match(viewSeg, /if \(this\.compactFace\(\)\) \{\s*r\.visible = entries\.slice\(0, 5\);/);
  // WeekList compact 脸同样绕开 FIXED 窗口 (Android wins 条件 !compactFace)
  assert.match(listSeg, /if \(this\.scrollEnabled === 1 \|\| this\.hasTable !== 1 \|\| entries\.length === 0 \|\| this\.compactFace\(\)\)/);
  // provider 侧真实宽度定档 (formProvider.getFormRect, API 20)
  assert.match(scheduleWidget, /const listRect = await this\.formRectVp\(formId\);\s*const isSmall = parseInt\(formDimension\) === 2\s*&& !\(listRect !== null && listRect\.width >= 150\);/);
  assert.match(scheduleWidget, /const viewRect = await this\.formRectVp\(formId\);\s*const isSmall = parseInt\(formDimension\) === 2\s*&& !\(viewRect !== null && viewRect\.width >= 150\);/);
});

test('compact three-day preview before semester start reads week one courses', () => {
  const compactLoader = scheduleWidget.slice(scheduleWidget.indexOf('private async loadCompactDays'));
  assert.match(compactLoader, /c\.day === dow && c\.inWeek\(1\)/);
  assert.doesNotMatch(compactLoader, /c\.day === dow && c\.inWeek\(week\)/);
});

test('wide preview observes database and preference invalidations and releases every subscription', () => {
  assert.match(widgetEdit, /repository\.observeAllTables\(/);
  assert.match(widgetEdit, /repository\.observeAllPeriodTables\(/);
  assert.match(widgetEdit, /TableObserver\.subscribe\('course_colors'/);
  assert.match(widgetEdit, /wideInstancePrefs\.on\('change'/);
  assert.match(widgetEdit, /wideAppPrefs\.on\('change'/);
  assert.match(widgetEdit, /for \(const unsubscribe of this\.widePreviewSubscriptions\)/);
  assert.match(widgetEdit, /wideAppPrefs\.off\('change'/);
  assert.match(widgetEdit, /wideInstancePrefs\.off\('change'/);
  assert.match(widgetEdit, /this\.wideCourseSubscriptions\.forEach\(\(unsubscribe: \(\) => void, tableId: number\)/);
  assert.match(widgetEdit, /if \(!currentTableIds\.has\(tableId\)\)/);
  assert.equal(widgetEdit.match(/this\.observeWidePreview\(\);/g)?.length, 1);
  assert.match(widgetEdit, /if \(this\.widePreviewTicker === 0\)/);
});

test('wide preview verifies the placed form before and after asynchronous loading', () => {
  assert.ok((widePreview.match(/getPublishedRunningFormInfos\(\)/g) ?? []).length >= 2);
  assert.match(widePreview, /WIDE_PREVIEW_UNAVAILABLE/);
});

test('collapsed gallery cards honor the same cooling and pressed-state contract as expanded variants', () => {
  const collapsed = widgetGallery.slice(widgetGallery.indexOf('CollapsedGroupCard(variant:'), widgetGallery.indexOf('ExpandedGroup(group:'));
  assert.match(collapsed, /&& !this\.isCooling\(variant\.key\) \? SLEEPY_PRESS_SCALE : 1/);
  assert.match(collapsed, /\.enabled\(!this\.isCooling\(variant\.key\)\)/);
  assert.match(collapsed, /if \(this\.isCooling\(variant\.key\)\) \{ return; \}/);
  assert.match(collapsed, /this\.pressedCardKey = '';/);
});

test('wide grid dates are always visible and WeekList grey days dim all header elements', () => {
  assert.match(widgetCards, /private dayDateLabel\(d: WideDayItem\): string \{ return d\.dateStr; \}/);
  assert.match(widgetCards, /\.opacity\(day\.grey \? 0\.6 : 1\)/);
});

test('TwoDay uses today and tomorrow and only shows its footer when a day has courses', () => {
  assert.match(scheduleWidget, /const todayFirst = true;/);
  assert.match(widgetCards, /this\.parseDays\(\)\.some\(\(day: TwoDayItem\): boolean => day\.courses\.length > 0\)/);
});

test('widget body and course taps use the shared main route without course-position parameters', () => {
  assert.match(widgetCards, /postCardRoute\(this, CARD_TARGET_TODAY, -1, 0, 0\)/);
  assert.doesNotMatch(widgetCards, /CARD_TARGET_SCHEDULE, course\.id/);
});

test('Today honors showDate and uses the selected-date navigation title', () => {
  assert.match(widgetCards, /@LocalStorageProp\('showDate'\) showDate: number = 1/);
  assert.match(widgetCards, /if \(this\.showDate === 1 && this\.isToday === 1 && this\.loading !== 1\)/);
  assert.match(scheduleWidget, /payload\.showDate = AppPrefs\.isShowDate\(context\) \? 1 : 0/);
  assert.match(scheduleWidget, /`\$\{data\.dateLabel\} · \$\{data\.dayName\}`/);
});

test('Today serializes conflict lanes and shares their geometry between windowing and rendering', () => {
  assert.match(scheduleWidget, /for \(const laneRow of weekLaneRows\(data\.courses, data\.timeJson\)\)/);
  assert.match(scheduleWidget, /payload\.todayRowsJson = JSON\.stringify\(todayRows\)/);
  assert.match(widgetCards, /@LocalStorageProp\('todayRowsJson'\)/);
  assert.match(widgetCards, /for \(const row of this\.parseTodayRows\(parsed\)\)/);
  assert.match(widgetCards, /stackCount \* TODAY_ROW_H_VP \+ \(stackCount - 1\) \* 3/);
  assert.match(widgetCards, /ForEach\(this\.windowedRows\(\), \(row: TodayLaneRow\)/);
  const keyLine = widgetCards.split('\n').find(line => line.includes('const key: string = `${this.coursesJson}|'));
  assert.ok(keyLine?.includes('${this.todayRowsJson}'), 'todayRowsJson must invalidate the memoized window');
});

test('TwoDay configure footer sends the instance id and the edit page consumes it', () => {
  // 配置按钮走 router 事件, formId 由扩展进程随 payload 下发到卡片 (@LocalStorageProp('formId')),
  // 再经 postCardAction 的 params 进 want.parameters, 由 CardDeepLink.readDeepLink 解析。
  // 不能用 AppStorage 中转 (跨进程不可见), 也不能在扩展进程调 delegator.startAbility。
  assert.match(widgetCards, /postWidgetConfigureRouter\(this, this\.formId\)/);
  assert.match(widgetCards, /@LocalStorageProp\('formId'\) formId: string = '';/);
  assert.match(scheduleWidget, /formId: string = '';/);
  assert.match(scheduleWidget, /\.formId=formId;/);
  assert.match(widgetCards, /params\.widgetFormId = formId;/);
  assert.match(widgetEdit, /AppStorage\.get<string>\('widgetConfigureFormId'\)/);
  assert.match(widgetEdit, /this\.formId = configureFormId/);
  assert.match(widgetEdit, /AppStorage\.delete\('widgetConfigureFormId'\)/);
});

test('WeekGrid renders the Android semester or empty-week states instead of a blank grid', () => {
  const grid = widgetCards.slice(widgetCards.indexOf('export struct WeekGridWidgetCard'), widgetCards.indexOf('export struct TwoDayWidgetCard'));
  assert.match(grid, /@LocalStorageProp\('semesterStatus'\)/);
  // 占位看整周七天 (weekHasCourses); 字段未下发的旧绑定数据才退回按 daysJson 列判定
  assert.match(grid, /\} else if \(!this\.hasTable \|\| this\.weekEmpty\(\)\) \{\s*this\.EmptyTableState\(\)/);
  assert.match(grid, /const days: WeekGridDayItem\[\] = this\.parseDays\(\);\s*return days\.length === 0 \|\| days\.every\(\(day: WeekGridDayItem\): boolean => day\.courses\.length === 0\);/);
  assert.match(grid, /this\.semesterStatus !== 0[\s\S]*?semester_not_started[\s\S]*?today_semester_out_hint/);
  assert.match(grid, /widget_create_schedule[\s\S]*?widget_open_sleepy/);
  assert.match(grid, /\.justifyContent\(FlexAlign\.Center\)/);
  assert.match(scheduleWidget, /bindingPayload\.semesterStatus = data\.semesterStatus/);
  assert.match(grid, /this\.semesterStatus === 1[\s\S]*?semester_not_started/);
});

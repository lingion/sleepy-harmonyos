// 展示层水合 + 显示净化 ↔ Android 契约 (2026-12-13)。
// Android 真源 worktree /tmp/parity/android-main @ b356e2349:
//   TimeTableEntity.kt:89-94 hydratedWith(periodTable, date) — 三字段替换
//     (nodesPerDay / timeJson=effectiveTimeJson(date) / smartConfigJson), 其余原样;
//   ScheduleViewModel.kt:90-100 effectiveCurrentTable / effectiveTableFor /
//     effectiveRenderTimeJson (= sanitize(effectiveCurrentTable.timeJson));
//   ScheduleViewModel.kt:62-67 currentWeekCourses 用 effectiveRenderTimeJson 归一化;
//   ScheduleViewModel.kt:103-107 periodValidation 读水合原值 (未净化, 非法可诊断);
//   ScheduleViewModel.kt:404-410 observeCourses combine(observeEffectivePeriodTable);
//   TimeTableUtils.kt:755-781 sanitizeTimeJsonForDisplay — 只 trim 合法钟点首尾空白,
//     非法值原样保留; 无改动返回原串; JSONArray 解析失败回落原串;
//   TodayScreen.kt:99-101 renderTj = effectiveTableFor(displayDate)?.timeJson?.let(::sanitize);
//   ScheduleScreen.kt:200 runFloatOccurrence 用 effectiveCurrentTable;
//   ScheduleScreen.kt:408/:458/:519/:559 网格/编辑器/详情全部传水合表 timeJson。
// 红绿: HYDRATION_PARITY_ROOT 指向 git show HEAD 导出树 (/tmp/parity/redcheck-hydration) 时红,
// 工作树绿。sanitize 行为用 typescript transpile + vm 真跑函数验证 (非纯文本断言)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';
import ts from 'typescript';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.HYDRATION_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const utils = read('entry/src/main/ets/utils/TimeTableUtils.ets');
const schedule = read('entry/src/main/ets/pages/SchedulePage.ets');
const today = read('entry/src/main/ets/pages/TodayPage.ets');

/** transpile 整个 TimeTableUtils.ets, require 全部走 passthrough 代理, 取真实导出函数 */
function loadUtils() {
  const js = ts.transpileModule(utils, {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const module = { exports: {} };
  const passthrough = new Proxy(function () {}, {
    get: (target, property) => {
      if (property === Symbol.toPrimitive) return () => '';
      return passthrough;
    },
    apply: () => passthrough
  });
  const context = vm.createContext({
    module, exports: module.exports, console, Error,
    require: () => passthrough
  });
  new vm.Script(`(function(require, module, exports) { ${js}\n})(require, module, exports);`).runInContext(context);
  return module.exports;
}

test('H1 sanitizeTimeJsonForDisplay 导出存在 (kt:763), 类包装层同口径', () => {
  assert.match(utils, /export function sanitizeTimeJsonForDisplay\(timeJson: string\): string/);
  assert.match(utils, /static sanitizeTimeJsonForDisplay\(timeJson: string\): string/);
});

test('H2 sanitize 行为: 合法钟点带首尾空白 → trim (kt:773-777)', () => {
  const { sanitizeTimeJsonForDisplay: sanitize } = loadUtils();
  assert.equal(typeof sanitize, 'function');
  const input = '[{"node":1,"start":" 08:00 ","end":"08:45\\t"},{"node":2,"start":"08:55","end":" 09:40"}]';
  const out = sanitize(input);
  const rows = JSON.parse(out);
  assert.equal(rows[0].start, '08:00');
  assert.equal(rows[0].end, '08:45');
  assert.equal(rows[1].end, '09:40');
  assert.equal(rows[0].node, 1);
});

test('H3 sanitize 行为: 非法钟点原样保留, 绝不修数据 (kt 注释 never repairs)', () => {
  const { sanitizeTimeJsonForDisplay: sanitize } = loadUtils();
  const input = '[{"node":1,"start":" 8:00 ","end":"25:99 "},{"node":2,"start":"  ","end":"xx:yy"}]';
  const out = sanitize(input);
  assert.equal(out, input, '全部非法 → 无改动, 原串返回');
  const mixed = '[{"node":1,"start":" 08:00 ","end":"9:99 "}]';
  const rows = JSON.parse(sanitize(mixed));
  assert.equal(rows[0].start, '08:00', '合法项 trim');
  assert.equal(rows[0].end, '9:99 ', '非法项一字不动');
});

test('H4 sanitize 行为: 坏 JSON / 非数组 / 非对象项 → 原串回落 (kt runCatching + optJSONObject)', () => {
  const { sanitizeTimeJsonForDisplay: sanitize } = loadUtils();
  assert.equal(sanitize('not json'), 'not json');
  assert.equal(sanitize('{"start":" 08:00 "}'), '{"start":" 08:00 "}', '对象非数组 → 原样');
  const withScalar = '[1,"x",{"node":1,"start":" 08:00 ","end":"08:45"},null]';
  const rows = JSON.parse(sanitize(withScalar));
  assert.equal(rows[0], 1);
  assert.equal(rows[1], 'x');
  assert.equal(rows[2].start, '08:00');
  assert.equal(rows[3], null);
});

test('H5 sanitize 行为: 无改动返回原串引用; 非字符串 start/end 跳过; 缓存命中一致', () => {
  const { sanitizeTimeJsonForDisplay: sanitize } = loadUtils();
  const clean = '[{"node":1,"start":"08:00","end":"08:45"}]';
  assert.equal(sanitize(clean), clean);
  const nonString = '[{"node":1,"start":800,"end":" 08:45 "}]';
  const rows = JSON.parse(sanitize(nonString));
  assert.equal(rows[0].start, 800, '非字符串不碰');
  assert.equal(rows[0].end, '08:45');
  const dirty = '[{"node":9,"start":" 21:45 ","end":"22:30"}]';
  assert.equal(sanitize(dirty), sanitize(dirty), '缓存命中结果一致');
});

test('H6 SchedulePage: effectiveTable 状态 + refreshEffectiveTable 三字段水合 + 竞态守卫', () => {
  assert.match(schedule, /@State effectiveTable: TimeTableEntity \| null = null/);
  assert.match(schedule, /private async refreshEffectiveTable\(\): Promise<void>/);
  assert.match(schedule, /repo\.effectivePeriodTable\(raw\.id\)/);
  assert.match(schedule, /if \(this\.selectedTableId !== raw\.id\)/);
  // 三字段替换 (TimeTableEntity.kt:91-93), 其余字段原样
  assert.match(schedule, /nodesPerDay: period\.nodesPerDay, timeJson: period\.effectiveTimeJson\(todayYmd\(\)\)/);
  assert.match(schedule, /smartConfigJson: period\.smartConfigJson/);
  assert.match(schedule, /startDate: raw\.startDate, maxWeek: raw\.maxWeek/);
  // 装载链两处接线: loadCourses 末尾 await + observeCourses 换表/课程流发射
  assert.match(schedule, /await this\.refreshEffectiveTable\(\);/);
  const observe = schedule.slice(schedule.indexOf('private observeCourses('));
  const observeBody = observe.slice(0, observe.indexOf('\n  }'));
  assert.ok(observeBody.includes('this.refreshEffectiveTable()'), 'observeCourses 必须接水合刷新');
});

test('H7 SchedulePage: displayTable/renderTimeJson getter (kt effectiveCurrentTable/effectiveRenderTimeJson)', () => {
  assert.match(schedule, /displayTable\(\): TimeTableEntity \| undefined/);
  assert.match(schedule, /hydrated\.id === this\.selectedTableId/);
  assert.match(schedule, /renderTimeJson\(\): string/);
  assert.match(schedule, /sanitizeTimeJsonForDisplay\(tj\)/);
  // currentWeekCourses 归一化走净化口径 (kt:65)
  const weekCourses = schedule.slice(schedule.indexOf('getWeekCourses('));
  const weekBody = weekCourses.slice(0, weekCourses.indexOf('\n  }'));
  assert.ok(weekBody.includes('this.renderTimeJson'), 'getWeekCourses 必须用 renderTimeJson');
  assert.ok(!weekBody.includes('this.currentTable?.timeJson'), '禁止直读原表兼容列');
});

test('H8 SchedulePage 展示消费点全部切到水合表: 详情/编辑器/手势层/双视图 (kt:408/458/519/559/200)', () => {
  assert.match(schedule, /timeJson: this\.displayTable\(\)\?\.timeJson \?\? ''/);
  assert.match(schedule, /table: this\.displayTable\(\) \?\? null/);
  const slotCalls = schedule.match(/slots: TimeTableUtils\.parseTimeSlotRows\(this\.(currentTable|displayTable)\(\)\?\.timeJson \?\? ''\)/g) ?? [];
  assert.ok(slotCalls.length >= 2, '手势层 + CardsGridView 槽位表共 2 处');
  for (const call of slotCalls) {
    assert.ok(call.includes('displayTable'), `槽位表必须读水合表: ${call}`);
  }
  // 拖拽落库走水合表 (runFloatOccurrence kt:200)
  const drag = schedule.slice(schedule.indexOf('private async commitDragMove('));
  const dragHead = drag.slice(0, 600);
  assert.ok(dragHead.includes('this.displayTable'), 'commitDragMove 必须用 displayTable');
  // 分享保持原始表 (kt ShareScheduleSheet 消费原始 table)
  assert.match(schedule, /ShareScheduleSheet\(\{\s*table: this\.currentTable\(\) \?\? null/);
});

test('H9 TodayPage: 水合 + 净化按展示日期解析 (kt TodayScreen:99-101), 诊断读未净化原值', () => {
  assert.match(today, /sanitizeTimeJsonForDisplay/);
  assert.match(today, /private async refreshRenderTimeJson\(table: TimeTableEntity, tableId: number, date: Date\)/);
  assert.match(today, /period\.effectiveTimeJson\(dateToYmd\(date\)\)/);
  assert.match(today, /if \(this\.observedTableId !== tableId\)/);
  // 冲突诊断读水合原值 (kt periodValidation), 不读净化串
  assert.match(today, /validateTimeJson\(\s*this\.hydratedTimeJson !== '' \? this\.hydratedTimeJson : this\.timeJson\)/);
  // 展示日期变化 (最近有课日 ↔ 今天) 重解析 + 防循环守卫
  assert.match(today, /this\.renderDateMs !== displayDate\.getTime\(\)/);
  assert.match(today, /this\.refreshRenderTimeJson\(this\.table, this\.observedTableId, displayDate\)/);
  // 旧直读兼容列形态禁止回潮
  assert.doesNotMatch(today, /this\.timeJson = this\.table\.timeJson;/);
});

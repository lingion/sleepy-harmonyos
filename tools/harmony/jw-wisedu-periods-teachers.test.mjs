// 金智教务的逐周教师与节次时间：真正执行解析器和抓取脚本，不访问任何学校网站。
// 运行：node --test tools/harmony/jw-wisedu-periods-teachers.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const root = new URL('../../', import.meta.url).pathname;
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');

const cache = new Map();
function load(relative) {
  const filename = path.resolve(root, 'entry/src/main/ets', relative);
  const file = filename.endsWith('.ets') ? filename : `${filename}.ets`;
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${code}\n})`, { filename: file })(
    (name) => load(path.resolve(path.dirname(file), name)), module, module.exports);
  return module.exports;
}

const { JwWiseduParser } = load('jw/JwWiseduParser');
const { WISEDU_FETCH_JS, SEU_WISEDU_PATCH } = load('jw/JwLoginFetchJs');

// ─── 解析器 ───────────────────────────────────────────────

const row = { KCM: '测试课程', SKJS: '教师甲', SKZC: '111110111111', SKXQ: '2', KSJC: '3', JSJC: '4', JASMC: '逸01大', JXBID: 'A1' };
const cell = (week, node, teacher, clazz = 'A1') => ({ JXBID: clazz, ZC: week, XQ: 2, JC: node, JSM: teacher });
const parse = (timetables, rows = [row]) => {
  const datas = { xskcb: { rows } };
  if (timetables !== undefined) datas.timetables = timetables;
  return new JwWiseduParser(JSON.stringify({ code: '0', datas })).generateCourseList();
};
const brief = (courses) => courses.map((c) =>
  `${c.teacher} ${c.day}/${c.startNode}-${c.endNode}/${c.startWeek}-${c.endWeek}/${c.type}`);
const original = ['教师甲 2/3-4/1-5/0', '教师甲 2/3-4/7-12/0'];

test('某一周换了教师时按逐周教师拆分', () => {
  const cells = [];
  for (let week = 1; week <= 12; week++) {
    if (week === 6) continue;
    for (const node of [3, 4]) cells.push(cell(week, node, week === 12 ? '教师乙' : '教师甲'));
  }
  const expected = ['教师甲 2/3-4/1-5/0', '教师甲 2/3-4/7-11/0', '教师乙 2/3-4/12-12/0'];
  assert.deepEqual(brief(parse(cells)), expected);
  // 只给出换教师的那一周也一样，接口返回顺序不影响结果。
  assert.deepEqual(brief(parse([cell(12, 4, '教师乙'), cell(12, 3, '教师乙')])), expected);
  assert.deepEqual(brief(parse([...cells].reverse())), expected);
});

test('逐周教师不完整或无法对应时保留原教师', () => {
  const cases = {
    没有逐周教师: undefined,
    逐周教师不是数组: {},
    别的教学班: [cell(12, 3, '教师乙', 'B2'), cell(12, 4, '教师乙', 'B2')],
    教师为空: [cell(12, 3, ''), cell(12, 4, '')],
    只有其中一节: [cell(12, 3, '教师乙')],
    两节教师不同: [cell(12, 3, '教师乙'), cell(12, 4, '教师丙')],
    同一格两个教师: [cell(12, 3, '教师乙'), cell(12, 3, '教师丙'), cell(12, 3, '教师乙'), cell(12, 4, '教师乙')],
    节次不是整数: [cell(12, '3x', '教师乙'), cell(12, 4, '教师乙')],
    含空元素: [null, cell(12, 4, '教师乙')],
  };
  for (const [name, cells] of Object.entries(cases)) assert.deepEqual(brief(parse(cells)), original, name);
});

test('教师分组按首次出现的周排序，第一周的教师排在前面', () => {
  const courses = parse([cell(1, 3, '教师丙'), cell(1, 4, '教师丙'), cell(3, 3, '教师乙'), cell(3, 4, '教师乙')]);
  assert.deepEqual(brief(courses), ['教师丙 2/3-4/1-1/0', '教师甲 2/3-4/2-2/0', '教师甲 2/3-4/4-5/0',
    '教师甲 2/3-4/7-12/0', '教师乙 2/3-4/3-3/0']);
});

test('教学班为空或结束节次很大时仍正常返回', () => {
  assert.deepEqual(brief(parse([cell(12, 3, '教师乙', '')], [{ ...row, JXBID: '' }])), original);
  assert.equal(parse([cell(1, 3, '教师乙')], [{ ...row, JSJC: 2000000000 }]).length, 2);
});

// ─── 抓取脚本 ─────────────────────────────────────────────

const seuScript = WISEDU_FETCH_JS
  .split("var pathOk = location.pathname.indexOf('/jwapp/') >= 0;")
  .join("var pathOk = location.hostname === 'ehall.seu.edu.cn';")
  .split("var selects = document.querySelectorAll('select');").join(SEU_WISEDU_PATCH);
const emptySchedule = { datas: { xskcb: { rows: [] } } };

async function run(script, options = {}) {
  const o = { pathname: '/jwapp/sys/wdkb/*default/index.do', hostname: 'example.edu.cn', schedule: emptySchedule,
    status: 200, selected: null, termRows: [{ DM: '2026-2027-1' }], cellText: [], pageText: '', slowMs: 0, ...options };
  const calls = [];
  const delays = [];
  let now = 0;
  let bridge = null;
  const document = {
    querySelector: (key) => key === '#dqxnxq2' ? o.selected : null,
    querySelectorAll: (key) => key.includes('jcdm') ? o.cellText.map((innerText) => ({ innerText })) : [],
    body: { innerText: o.pageText }
  };
  const optional = (hangs, body) => {
    if (hangs) return new Promise(() => {});
    if (body === undefined) return { ok: false, status: 403, json: async () => { throw new Error('不是 JSON'); } };
    return { ok: true, status: 200, json: async () => body };
  };
  const fetch = async (url, init = {}) => {
    calls.push({ url, init });
    if (url.includes('xskcb/xskcb.do')) {
      now += o.slowMs;
      return { ok: o.status === 200, status: o.status, text: async () => JSON.stringify(o.schedule) };
    }
    if (url.includes('jshkcb/jc.do')) {
      return optional(o.periodHangs, o.periodRows && { datas: { jc: { rows: o.periodRows } } });
    }
    if (url.includes('getMyTimetables.do')) {
      return optional(o.cellsHang, o.cells && { code: '0', datas: { timetables: o.cells } });
    }
    if (url.includes('dqxnxq.do')) return { ok: true, status: 200, json: async () => ({ datas: { dqxnxq: { rows: o.termRows } } }) };
    return { ok: true, status: 200 };
  };
  vm.runInNewContext(script, {
    Date: { now: () => now },
    setTimeout: (callback, delay) => { delays.push(delay); setImmediate(callback); },
    location: { pathname: o.pathname, hostname: o.hostname }, document, fetch,
    window: { __sleepyBridge: { onWiseduResult: (value) => { bridge = JSON.parse(value); } } }
  }, { timeout: 1000 });
  for (let i = 0; i < 30 && bridge === null; i++) await new Promise((resolve) => setImmediate(resolve));
  assert.ok(bridge, '脚本必须回传结果');
  return { bridge, calls, delays };
}

const ten = ['08:00-08:45', '08:50-09:35', '09:55-10:40', '10:45-11:30', '11:35-12:20', '13:30-14:15', '14:20-15:05',
  '15:25-16:10', '16:15-17:00', '17:05-17:50'].map((v, i) => ({ DM: String(i + 1), KSSJ: v.split('-')[0], JSSJ: v.split('-')[1] }));

test('页面没有节次时间时采用接口的十节，并按节号排序', async () => {
  const { bridge } = await run(WISEDU_FETCH_JS, { periodRows: [...ten].reverse() });
  assert.deepEqual(bridge.periods.map((p) => p.node), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
  assert.deepEqual(bridge.periods[9], { node: 10, start: '17:05', end: '17:50' });
});

test('接口节次多于页面才采用接口，数量相同以页面为准', async () => {
  let r = await run(WISEDU_FETCH_JS, { periodRows: ten, pageText: '1 08:00~08:45' });
  assert.equal(r.bridge.periods.length, 10);
  r = await run(WISEDU_FETCH_JS, { periodRows: ten.slice(0, 2), pageText: '1 08:10~08:55\n2 09:00~09:45' });
  assert.deepEqual(r.bridge.periods.map((p) => p.start), ['08:10', '09:00']);
});

test('页面节次格里的空白和换行都能识别', async () => {
  const { bridge } = await run(WISEDU_FETCH_JS, { cellText: ['1\n08:00~08:45', '2 08:50~09:35', '3:09:55~10:40'] });
  assert.deepEqual(bridge.periods.map((p) => `${p.node} ${p.start}-${p.end}`),
    ['1 08:00-08:45', '2 08:50-09:35', '3 09:55-10:40']);
});

test('节次时间规范化，不可用的行丢弃，互相矛盾时整份作废', async () => {
  let r = await run(WISEDU_FETCH_JS, { periodRows: [
    { DM: '1', KSSJ: '8:00:00', JSSJ: '8:45:00' }, { DM: '2', KSSJ: '', JSSJ: null },
    { DM: 'x', KSSJ: '09:00', JSSJ: '09:45' }, { DM: '3', KSSJ: '10:45', JSSJ: '10:00' },
    { DM: '100', KSSJ: '11:00', JSSJ: '11:45' }, { DM: '4', KSSJ: '10:00', JSSJ: '10:00' }] });
  assert.deepEqual(r.bridge.periods, [{ node: 1, start: '08:00', end: '08:45' }]);
  r = await run(WISEDU_FETCH_JS, { periodRows: [...ten, { DM: '1', KSSJ: '08:30', JSSJ: '09:15' }] });
  assert.deepEqual(r.bridge.periods, []);
});

test('两个附加接口被拒绝或不返回时课表照常导入', async () => {
  let r = await run(WISEDU_FETCH_JS, { pageText: '1 08:00~08:45' });
  assert.equal(r.bridge.ok, true);
  assert.deepEqual(r.bridge.periods, [{ node: 1, start: '08:00', end: '08:45' }]);
  r = await run(WISEDU_FETCH_JS, { periodHangs: true, cellsHang: true });
  assert.equal(r.bridge.ok, true);
  assert.deepEqual([...r.delays].sort(), [4000, 8000]);
});

test('教务很慢时附加接口只用总时限前剩下的时间', async () => {
  let r = await run(WISEDU_FETCH_JS, { periodHangs: true, cellsHang: true, slowMs: 16500 });
  assert.equal(r.bridge.ok, true);
  assert.ok(r.delays.length > 0 && r.delays.every((d) => d <= 500), String(r.delays));
  r = await run(WISEDU_FETCH_JS, { periodHangs: true, cellsHang: true, slowMs: 19000 });
  assert.equal(r.bridge.ok, true);
  assert.ok(r.delays.every((d) => d <= 0), String(r.delays));
});

test('逐周教师用同一学期请求，只并入五个字段，并能交给解析器拆分', async () => {
  const schedule = { datas: { xskcb: { rows: [row] } } };
  const cells = [3, 4].map((node) => ({ ...cell(12, node, '教师乙'), BJMC: '不需要的班级' }));
  const { bridge, calls } = await run(WISEDU_FETCH_JS, { schedule, cells });
  const body = (part) => calls.find((c) => c.url.includes(part)).init.body;
  assert.equal(body('getMyTimetables.do'), 'XNXQDM=2026-2027-1');
  assert.equal(body('getMyTimetables.do'), body('xskcb/xskcb.do'));
  assert.deepEqual(JSON.parse(bridge.data).datas.timetables, [3, 4].map((node) => cell(12, node, '教师乙')));
  assert.deepEqual(brief(new JwWiseduParser(bridge.data).generateCourseList()),
    ['教师甲 2/3-4/1-5/0', '教师甲 2/3-4/7-11/0', '教师乙 2/3-4/12-12/0']);
});

test('没有逐周教师时课表响应逐字不变', async () => {
  const schedule = { datas: { xskcb: { rows: [row] } } };
  for (const options of [{}, { cellsHang: true }, { cells: {} }, { cells: [] }]) {
    const { bridge } = await run(WISEDU_FETCH_JS, { schedule, ...options });
    assert.equal(bridge.ok, true);
    assert.equal(bridge.data, JSON.stringify(schedule));
  }
});

test('东南大学复用同一脚本，学期选择和附加接口都生效', async () => {
  assert.ok(seuScript.includes(SEU_WISEDU_PATCH));
  const { bridge, calls } = await run(seuScript, { pathname: '/', hostname: 'ehall.seu.edu.cn', periodRows: ten,
    selected: { value: '2027-2028-1' }, termRows: [{ DM: '2026-2027-1' }, { DM: '2027-2028-1' }] });
  assert.equal(bridge.ok, true);
  assert.equal(bridge.periods.length, 10);
  assert.equal(calls.find((c) => c.url.includes('getMyTimetables.do')).init.body, 'XNXQDM=2027-2028-1');
});

test('课表接口失败时不请求附加接口', async () => {
  const { bridge, calls } = await run(WISEDU_FETCH_JS, { status: 403 });
  assert.equal(bridge.ok, false);
  assert.ok(!calls.some((c) => c.url.includes('jc.do') || c.url.includes('getMyTimetables.do')));
});

// 东北大学分段 ICS 的节次重建: 直接执行 .ets 源码, 用例与夹具对应安卓 realNeuFileKeepsAtomicBlocksAndSurvivesReexport (lingion/sleepy#572)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = 'entry/src/main/ets/';

function makeLoader(nativeStubs) {
  const cache = new Map();
  function load(absPath) {
    const filename = absPath.endsWith('.ets') ? absPath : `${absPath}.ets`;
    if (cache.has(filename)) return cache.get(filename).exports;
    const module = { exports: {} };
    cache.set(filename, module);
    const compiled = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
    }).outputText;
    const requireLocal = (specifier) => {
      if (Object.prototype.hasOwnProperty.call(nativeStubs, specifier)) return nativeStubs[specifier];
      // utils 目录内部以 ./AppPrefs 引用同一模块
      if (specifier === './AppPrefs' && nativeStubs['../utils/AppPrefs']) return nativeStubs['../utils/AppPrefs'];
      assert.ok(specifier.startsWith('.'), `Native dependency without stub: ${specifier} (from ${filename})`);
      return load(path.resolve(path.dirname(filename), specifier));
    };
    vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
      requireLocal, module, module.exports);
    return module.exports;
  }
  return (relative) => load(path.resolve(ROOT, ETS, relative));
}

const load = makeLoader({
  '@kit.AbilityKit': {}, '@kit.BasicServicesKit': {}, '../utils/AppPrefs': { prefsContextOrNull: () => null }
});
const { TimeTableEntity } = load('model/ScheduleData');
const { exportIcs } = load('parser/ScheduleExporter');
const { parseSchedule } = load('parser/ScheduleParser');
const parse = (text) => parseSchedule(text, 9, '#FF6750A4');
const fixture = fs.readFileSync(new URL('./fixtures/neu-schedule-2026-2027-1.ics', import.meta.url), 'utf8');

const spans = (courses) => {
  const out = {};
  for (const c of courses) {
    const key = `${c.day}/${c.startNode}/${c.step}`;
    const [from, to] = out[key] ?? [c.startWeek, c.endWeek];
    out[key] = [Math.min(from, c.startWeek), Math.max(to, c.endWeek)];
  }
  return out;
};

test('真实东北大学文件: 连排课不拉长单块课, 节次时间不倒挂, 导出再导入一致', () => {
  const first = parse(fixture);
  assert.deepEqual([...new Set(first.courses.map((c) => `${c.startNode}+${c.step}`))].sort(),
    ['1+2', '1+4', '3+2', '5+2', '5+4', '7+2', '9+4']);
  assert.equal(first.nodesPerDay, 12);
  assert.ok(first.courses.every((c) => !c.ownTime), '节次由教学块确定, 不再保留自定义时间');
  const rows = JSON.parse(first.timeJson);
  assert.deepEqual(rows.map((r) => r.node), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
  for (const r of rows) assert.ok(r.start < r.end, JSON.stringify(r));
  for (let i = 1; i < rows.length; i++) assert.ok(rows[i - 1].start < rows[i].start, `第 ${i + 1} 节`);
  assert.deepEqual([1, 3, 5, 7, 9].map((n) => rows[n - 1].start), ['08:00', '10:00', '14:00', '16:00', '18:30']);
  assert.deepEqual([2, 4, 6, 8, 12].map((n) => rows[n - 1].end), ['09:40', '11:40', '15:40', '17:40', '22:00']);

  const table = new TimeTableEntity({ id: 7, name: 'neu', startDate: first.startDate,
    maxWeek: Math.max(...first.courses.map((c) => c.endWeek)), nodesPerDay: first.nodesPerDay, timeJson: first.timeJson });
  const second = parse(exportIcs(table, first.courses));
  assert.equal(second.courses.length, first.courses.length);
  assert.equal(second.nodesPerDay, 12);
  assert.deepEqual(spans(second.courses), spans(first.courses));
});

test('显式节次优先; 终点对不上任何块时按起点块的每节时长折算', () => {
  const event = (name, start, end, extra = []) => ['BEGIN:VEVENT', `SUMMARY:${name}`, `DTSTART:20260907T${start}00`,
    `DTEND:20260907T${end}00`, ...extra, 'END:VEVENT'];
  const result = parse(['BEGIN:VCALENDAR', 'PRODID:-//NEU_Wisedu2Wakeup//CN',
    ...event('甲', '0800', '0940'), ...event('乙', '0800', '1030'),
    ...event('丙', '1400', '1540', ['DESCRIPTION:第9 - 10节']), 'END:VCALENDAR'].join('\r\n'));
  assert.deepEqual(result.courses.map((c) => [c.courseName, c.startNode, c.step]),
    [['甲', 1, 2], ['乙', 1, 3], ['丙', 9, 2]]);
});

test('起止时刻相同的事件仍按起点块占一节, 不丢课', () => {
  const event = (name, start, end) => ['BEGIN:VEVENT', `SUMMARY:${name}`, `DTSTART:20260907T${start}00`,
    `DTEND:20260907T${end}00`, 'END:VEVENT'];
  const result = parse(['BEGIN:VCALENDAR', 'PRODID:-//NEU_Wisedu2Wakeup//CN',
    ...event('甲', '0800', '0940'), ...event('乙', '0800', '0800'), 'END:VCALENDAR'].join('\r\n'));
  assert.deepEqual(result.courses.map((c) => [c.courseName, c.startNode, c.step]),
    [['甲', 1, 2], ['乙', 1, 1]]);
  assert.equal(result.nodesPerDay, 2);
});

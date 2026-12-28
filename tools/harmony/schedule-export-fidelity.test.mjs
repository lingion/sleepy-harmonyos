// 课表导出再导入的保真契约: 直接执行 .ets 源码, 用例对应安卓 ScheduleIcsFidelityTest 与 ScheduleJsonFidelityTest。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';
import { execFileSync } from 'node:child_process';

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
const { CourseEntity, TimeTableEntity } = load('model/ScheduleData');
const { exportIcs, exportWakeUpJson, exportWakeUpShareText } = load('parser/ScheduleExporter');
const { parseSchedule } = load('parser/ScheduleParser');

const table = (init = {}) => new TimeTableEntity({ id: 1, name: '大三,上;A', startDate: '2026-09-07', maxWeek: 20,
  nodesPerDay: 2, timeJson: JSON.stringify([{ node: 0, start: '07:00', end: '07:45' },
    { node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' }]), ...init });
const course = (init = {}) => new CourseEntity({ id: 3, tableId: 1, courseName: '高数', teacher: '张三', room: 'A101',
  day: 2, startNode: 1, step: 2, startWeek: 1, endWeek: 15, ...init });
const parse = (text) => parseSchedule(text, 9, '#FF6750A4');
const roundTrip = (...courses) => parse(exportIcs(table(), courses));
const unfold = (text) => text.replaceAll('\r\n ', '');

test('ICS 指定周次只在选中的周生成单次事件, 再导入还原成同一门指定周次课程', () => {
  const text = unfold(exportIcs(table(), [course({ type: 3, startWeek: 1, endWeek: 9, selectedWeeks: '1,3,4,9' })]));
  assert.doesNotMatch(text, /RRULE:/);
  assert.deepEqual([...text.matchAll(/DTSTART:(\d{8})/g)].map((m) => m[1]),
    ['20260908', '20260922', '20260929', '20261103']);
  const rows = parse(text).courses;
  assert.deepEqual(rows.map((c) => [c.type, c.selectedWeeks, c.startWeek, c.endWeek]), [[3, '1,3,4,9', 1, 9]]);
});

test('ICS 学期起始日以文件里写明的开学日期为准, 第一周没有课也不错位', () => {
  const result = roundTrip(course({ startWeek: 3, endWeek: 10 }));
  assert.equal(result.startDate, '2026-09-07');
  assert.deepEqual(result.courses.map((c) => [c.startWeek, c.endWeek]), [[3, 10]]);
});

test('ICS 没有写明开学日期时仍以最早一次课所在周的周一为准', () => {
  const result = parse(['BEGIN:VCALENDAR', 'BEGIN:VEVENT', 'SUMMARY:高数', 'DTSTART:20260923T080000',
    'DTEND:20260923T094000', 'DESCRIPTION:第1 - 2节', 'END:VEVENT', 'END:VCALENDAR'].join('\r\n'));
  assert.equal(result.startDate, '2026-09-21');
  assert.equal(result.courses[0].startWeek, 1);
});

test('ICS 隔周课: 中间断开的两段不连成一段, 同教室正好衔接的两段合并', () => {
  const spans = (a, b) => roundTrip(course({ type: 1, startWeek: a[0], endWeek: a[1] }),
    course({ type: 1, startWeek: b[0], endWeek: b[1] })).courses.map((c) => [c.type, c.startWeek, c.endWeek]);
  assert.deepEqual(spans([1, 5], [11, 15]), [[1, 1, 5], [1, 11, 15]]);
  assert.deepEqual(spans([1, 5], [7, 15]), [[1, 1, 15]]);
});

test('ICS 没有教室时教师与自定义时间不串行', () => {
  const [row] = roundTrip(course({ room: '', ownTime: true, startTime: '08:10', endTime: '09:40' })).courses;
  assert.deepEqual([row.room, row.teacher, row.ownTime, row.startTime, row.endTime], ['', '张三', true, '08:10', '09:40']);
});

test('旧版 Sleepy 导出的 ICS 省略空行, 按内容识别教师与时间', () => {
  const [row] = parse(['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Sleepy//课程表//ZH', 'BEGIN:VEVENT',
    'DTSTART:20260908T081000', 'DTEND:20260908T094000', 'RRULE:FREQ=WEEKLY;BYDAY=TU;UNTIL=20261215T235959Z',
    'SUMMARY:高数', 'DESCRIPTION:第1 - 2节\\n张三\\n08:10-09:40', 'END:VEVENT', 'END:VCALENDAR', ''].join('\n')).courses;
  assert.deepEqual([row.room, row.teacher, row.startTime, row.endTime], ['', '张三', '08:10', '09:40']);
});

test('ICS 行尾为 CRLF 且每行不超过 75 字节, 特殊字符、备注、课表名与总周数往返不变', () => {
  const source = course({ courseName: '线性代数,A 班;\\甲', note: '带计算器\n第二行',
    room: '第一教学楼东区三层多媒体阶梯教室😀,靠近北侧楼梯的那一间;备用教室B座401' });
  const text = exportIcs(table(), [source]);
  assert.ok(text.endsWith('END:VCALENDAR\r\n'));
  const lines = text.split('\r\n');
  assert.ok(lines.every((line) => !line.includes('\n') && Buffer.byteLength(line, 'utf8') <= 75));
  assert.doesNotMatch(text, /\uFFFD/);
  const result = parse(text);
  assert.deepEqual([result.tableName, result.maxWeek], ['大三,上;A', 20]);
  const [row] = result.courses;
  assert.deepEqual([row.courseName, row.room, row.note], [source.courseName, source.room, source.note]);
});

test('ICS 指定日期的课程保留日期与周次', () => {
  const [row] = roundTrip(course({ fixedDate: '2026-09-22', startWeek: 3, endWeek: 3 })).courses;
  assert.deepEqual([row.fixedDate, row.startWeek], ['2026-09-22', 3]);
});

test('ICS 作息表里查不到的节次用占位时间导出, 再导入时不混进作息', () => {
  const result = roundTrip(course(), course({ id: 4, courseName: '晚课', startNode: 11 }));
  assert.deepEqual(JSON.parse(result.timeJson).map((r) => r.node), [1, 2]);
  assert.equal(result.courses.find((c) => c.courseName === '晚课').startNode, 11);
});

test('ICS 导出端与安卓写同一组扩展字段', () => {
  const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? path.resolve(ROOT, '../../../sleepy');
  const source = execFileSync('git', ['-C', androidRoot, 'show', `${process.env.SLEEPY_ANDROID_REVISION || 'github/main'}:` +
    'app/src/main/java/com/lingion/sleepy/data/parser/ScheduleExporter.kt'], { encoding: 'utf8' });
  const fields = (text) => [...new Set(text.match(/X-SLEEPY-[A-Z-]*[A-Z](?=:)/g))].sort();
  assert.deepEqual(fields(fs.readFileSync(path.join(ROOT, ETS, 'parser/ScheduleExporter.ets'), 'utf8')), fields(source));
});

test('WakeUp JSON 与分享文本保留颜色模式, 课前时段的课程仍可导入', () => {
  const custom = course({ note: '带计算器', alias: '数分', color: '#FF112233', colorMode: 2 });
  const edge = course({ courseName: '早读', startNode: 0, step: 1, isIrregularNode: true });
  for (const text of [exportWakeUpJson(table(), [custom, edge]), exportWakeUpShareText(table(), [custom, edge])]) {
    const [a, b] = parse(text).courses;
    assert.deepEqual([a.note, a.alias, a.colorMode], ['带计算器', '数分', 2]);
    assert.deepEqual([b.startNode, b.isIrregularNode], [0, true]);
  }
});

test('JSON 里的 null 按没有填写处理, 越界的课程计入未导入条目', () => {
  const result = parse(JSON.stringify({ name: '表', courses: [
    { name: '正常', teacher: null, position: null, note: null, color: null, day: 1, startNode: 1, step: 2 },
    { name: '星期越界', day: 0, startNode: 1, step: 2 },
    { name: '步长为零', day: 1, startNode: 1, step: 0 },
    { name: '节次为零', day: 1, startNode: 0, step: 1 }] }));
  assert.deepEqual(result.courses.map((c) => [c.courseName, c.teacher, c.room, c.note]), [['正常', '', '', '']]);
  assert.equal(result.droppedLines.length, 3);
});

// 外部 ICS / CSV / 网页表格导入的解析契约: 直接执行 .ets 源码。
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

const parser = () => makeLoader({
  '@kit.AbilityKit': {}, '@kit.BasicServicesKit': {}, '../utils/AppPrefs': { prefsContextOrNull: () => null }
})('parser/ScheduleParser');

const calendar = (...events) => ['BEGIN:VCALENDAR', ...events.flatMap((e) => ['BEGIN:VEVENT', ...e, 'END:VEVENT']),
  'END:VCALENDAR'].join('\r\n');

function inZone(zone, body) {
  const previous = process.env.TZ;
  process.env.TZ = zone;
  try {
    body();
  } finally {
    if (previous === undefined) delete process.env.TZ; else process.env.TZ = previous;
  }
}

test('ICS 只给 COUNT 时按次数和间隔推出结束周', () => {
  const { parseSchedule } = parser();
  const event = (name, rule) => [`SUMMARY:${name}`, 'DTSTART:20260302T080000', 'DTEND:20260302T094000', `RRULE:${rule}`];
  const rows = parseSchedule(calendar(
    event('每周', 'FREQ=WEEKLY;COUNT=16'),
    event('隔周', 'FREQ=WEEKLY;INTERVAL=2;COUNT=8'),
    event('一周两次', 'FREQ=WEEKLY;BYDAY=MO,WE;COUNT=16')
  ), 1, '#FF0000').courses.map((c) => [c.courseName, c.startWeek, c.endWeek, c.type]).sort();
  assert.deepEqual(rows, [['一周两次', 1, 8, 0], ['每周', 1, 16, 0], ['隔周', 1, 15, 1]].sort());
});

test('ICS 间隔三周及以上时只生成实际发生的周', () => {
  const { parseSchedule } = parser();
  const event = (name, rule) => [`SUMMARY:${name}`, 'DTSTART:20260302T080000', 'DTEND:20260302T094000', `RRULE:${rule}`];
  const weeks = (rule) => parseSchedule(calendar(event('实验', rule)), 1, '#FF0000').courses
    .map((c) => [c.startWeek, c.endWeek, c.type]).sort((a, b) => a[0] - b[0]);
  assert.deepEqual(weeks('FREQ=WEEKLY;INTERVAL=4;COUNT=5'), [1, 5, 9, 13, 17].map((w) => [w, w, 0]));
  assert.deepEqual(weeks('FREQ=WEEKLY;INTERVAL=3;UNTIL=20260420T235959'), [1, 4, 7].map((w) => [w, w, 0]));
});

test('ICS 的 UTC 时间换算成本地时间, 实际起止时间保留为自定义时间', () => {
  inZone('Asia/Shanghai', () => {
    const [row] = parser().parseSchedule(calendar(['SUMMARY:晚课', 'DTSTART:20260301T230000Z',
      'DTEND:20260302T004000Z', 'RRULE:FREQ=WEEKLY;COUNT=2']), 1, '#FF0000').courses;
    assert.deepEqual([row.day, row.ownTime, row.startTime, row.endTime, row.startWeek, row.endWeek],
      [1, true, '07:00', '08:40', 1, 2]);
  });
});

test('ICS 文本字段还原转义', () => {
  const [row] = parser().parseSchedule(calendar(['SUMMARY:数据\\, 结构\\; 上', 'DTSTART:20260302T080000',
    'DTEND:20260302T094000', 'DESCRIPTION:第1 - 2节\\n教一\\,101\\n张\\\\老师']), 1, '#FF0000').courses;
  assert.deepEqual([row.courseName, row.room, row.teacher], ['数据, 结构; 上', '教一,101', '张\\老师']);
});

test('CSV 识别星期一、礼拜一和单个汉字, 解析不了的行计入丢弃行', () => {
  const result = parser().parseSchedule(['课程,教师,星期,节次,周次',
    '甲,张,星期一,1-2,1-16', '乙,张,礼拜二,1-2,1-16', '丙,张,三,1-2,1-16', '丁,张,周天,1-2,1-16',
    '戊,张,某天,1-2,1-16', '己,张,星期一,不详,1-16'].join('\n'), 1, '#FF0000');
  assert.deepEqual(result.courses.map((c) => c.day), [1, 2, 3, 7]);
  assert.equal(result.droppedLines.length, 2);
  assert.match(result.droppedLines[0], /戊/);
  assert.match(result.droppedLines[1], /己/);
});

test('网页表格同样报告丢弃行', () => {
  const row = (cells) => `<tr>${cells.map((c) => `<td>${c}</td>`).join('')}</tr>`;
  const result = parser().parseSchedule(`<table>${row(['课程', '教师', '星期', '节次', '周次'])}${
    row(['甲', '张', '星期五', '1-2', '1-16'])}${row(['乙', '张', '?', '1-2', '1-16'])}</table>`, 1, '#FF0000');
  assert.deepEqual(result.courses.map((c) => c.day), [5]);
  assert.equal(result.droppedLines.length, 1);
});

test('CSV 只按表头确定的那一种分隔符切分', () => {
  const { parseSchedule } = parser();
  const semicolon = parseSchedule('课程;教师;星期;节次;周次\n甲;张，李;1;1-2;1-4,6-8', 1, '#FF0000').courses;
  assert.deepEqual(semicolon.map((c) => [c.teacher, c.startWeek, c.endWeek]), [['张，李', 1, 4], ['张，李', 6, 8]]);
  const [comma] = parseSchedule('课程,教师,星期,节次,周次\n甲,张，李,1,1-2,1-16', 1, '#FF0000').courses;
  assert.equal(comma.teacher, '张，李');
});

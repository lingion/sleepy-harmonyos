// Stud.IP（德语区高校, Hannover/Oldenburg 候选）个人课表解析器：真正执行解析器，不访问任何学校网站。
// 对齐安卓 JwStudIpParserTest.kt（PR #580），逐条port全部用例。
// 运行：node --test tools/harmony/jw-studip-parser.test.mjs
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
// ArkTS 系统 kit (如 '@kit.ArkData') 不是仓内相对路径, 在 Node 沙箱里不存在、也不可 npm 安装；
// 用例只走到纯函数解析逻辑, 不会在模块顶层真正调用这些 kit API, 用空壳占位即可让依赖链装载。
function kitStub() {
  return new Proxy({}, { get: () => (() => undefined) });
}
function requireModule(name, fromDir) {
  if (!name.startsWith('.') && !name.startsWith('/')) return kitStub();
  return load(path.resolve(fromDir, name));
}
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
    (name) => requireModule(name, path.dirname(file)), module, module.exports);
  return module.exports;
}

const { JwStudIpParser, studIpSplitContent, studIpExtractRooms } = load('jw/JwStudIpParser');
const { JwParserRegistry } = load('jw/JwParserRegistry');
const { JwProtocol } = load('jw/JwProtocol');
const { JwSourceCalendar } = load('jw/JwSourceCalendar');

function course(name, room, teacher, day, startNode, endNode, startWeek, endWeek, startTime, endTime, credit = 0, note = '') {
  // JwParserSupport.courseOf 默认 credit=0/note=''，对齐安卓 JwCourse(credit: Float = 0f, note: String = "")。
  return { name, room, teacher, day, startNode, endNode, startWeek, endWeek, type: 0, startTime, endTime, credit, note };
}

// day "0" = 周一, day "2" = 周三（与 PHP getDisplayedDays() 回退域 0~6 一致）。
// 同一天内混了一条 "sem"（已选课）与一条 "virtual"（仅收藏）条目验证过滤。
const WRAPPED_ZERO_BASED = JSON.stringify({
  sleepyStudIp: true, semesterBegin: 1694390400, semesterEnd: 1702853999,
  schedule: {
    0: {
      e1: {
        start: 1000, end: 1130,
        content: '01-123 Einführung in die Informatik (Mustermann, Weber et al.)',
        title: 'Vorlesung(Raum 101)', color: '#4e89c1', type: 'sem'
      }
    },
    2: {
      e2: {
        start: 1400, end: 1530,
        content: 'Seminar Datenbanken (Lehmann)',
        title: 'Seminar', color: '#4e89c1', type: 'sem'
      },
      e3: {
        start: 1600, end: 1700,
        content: '99-000 Vorgemerkt (Niemand)',
        title: 'Vorlesung(Raum 999)', color: '#4e89c1', type: 'virtual'
      }
    }
  }
});

const RAW_SCHEDULE = JSON.stringify({
  4: {
    e1: {
      start: 915, end: 1045,
      content: 'Praktikum Softwaretechnik (Prof. Fischer, Dr. Wagner et al.)',
      title: 'Praktikum(Hörsaal 1), (Labor 2)', color: '#ff0000', type: 'sem'
    }
  }
});

test('兼容 0 起始星期键, 过滤 virtual 课程并拆分 content/title', () => {
  const courses = JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, WRAPPED_ZERO_BASED).generateCourseList();
  assert.deepEqual(courses, [
    // day key "0"（零基）-> 周一（day=1）
    course('Einführung in die Informatik', 'Raum 101', 'Mustermann, Weber et al.', 1, 1, 2, 1, 14, '10:00', '11:30'),
    // day key "2"（零基）-> 周三（day=3）；无课程编号前缀、无教室括号
    course('Seminar Datenbanken', '', 'Lehmann', 3, 1, 2, 1, 14, '14:00', '15:30'),
    // "virtual"（仅收藏, 未实际选课）条目在同一天 bucket 里, 必须被跳过
  ]);
});

test('稀疏星期与周一数组形式都走核心编号', () => {
  const bucket = { id: { start: 915, end: 1045, content: 'Mathe', title: '', type: 'sem' } };
  const parse = (schedule) => new JwStudIpParser(JSON.stringify({
    sleepyStudIp: true, semesterBegin: 1694390400, semesterEnd: 1702853999, schedule
  })).generateCourseList();
  assert.equal(parse({ 1: [], 2: bucket }).length, 1);
  assert.equal(parse({ 1: [], 2: bucket })[0].day, 3);
  assert.equal(parse([bucket])[0].day, 1);
  assert.equal(parse({ 6: bucket })[0].day, 7);
  assert.equal(parse({ 7: bucket }).length, 0);
  assert.equal(parse({ 0: bucket, 7: [] }).length, 0);
});

test('缺少学期日期与裸课表（未包裹）都被拒绝', () => {
  assert.equal(new JwStudIpParser(RAW_SCHEDULE).generateCourseList().length, 0);
  const missing = JSON.stringify({ sleepyStudIp: true, schedule: JSON.parse(RAW_SCHEDULE) });
  assert.equal(new JwStudIpParser(missing).generateCourseList().length, 0);
  assert.equal(JwSourceCalendar.resolveStartDate(missing, JwProtocol.TYPE_STUDIP, '2026-09-07'), '');
  assert.equal(JwSourceCalendar.resolveWeekCount(missing, JwProtocol.TYPE_STUDIP), 0);
});

test('跨柏林夏令时切换时裁剪不完整周', () => {
  const json = JSON.stringify({
    sleepyStudIp: true, schedule: JSON.parse(RAW_SCHEDULE),
    semesterBegin: 1711753200, semesterEnd: 1712872799
  });
  const course0 = new JwStudIpParser(json).generateCourseList()[0];
  assert.equal(JwSourceCalendar.resolveStartDate(json, JwProtocol.TYPE_STUDIP, '2026-09-07'), '2024-03-25');
  assert.equal(JwSourceCalendar.resolveWeekCount(json, JwProtocol.TYPE_STUDIP), 3);
  assert.equal(course0.room, 'Hörsaal 1/Labor 2');
  assert.equal(course0.day, 5);
  assert.equal(course0.startWeek, 2);
  assert.equal(course0.endWeek, 2);
});

test('提供真实学期边界时换算真正周数', () => {
  const begin = 1694383200;
  const end = 1702853999;
  const json = JSON.stringify({
    sleepyStudIp: true,
    schedule: { 0: { e1: { start: 800, end: 930, content: 'Mathematik I (Prof. Klein)', title: '(Raum A)', type: 'sem' } } },
    semesterBegin: begin, semesterEnd: end
  });
  const course0 = JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, json).generateCourseList()[0];
  assert.equal(JwSourceCalendar.resolveStartDate(json, JwProtocol.TYPE_STUDIP, ''), '2023-09-11');
  assert.equal(course0.startWeek, 1);
  assert.equal(course0.endWeek, 14);
});

test('非法时间与畸形 JSON 都优雅跳过', () => {
  const badTime = JSON.stringify({
    sleepyStudIp: true, semesterBegin: 1694390400, semesterEnd: 1702853999,
    schedule: { 0: { e1: { start: 2500, end: 2600, content: 'X (Y)', title: '(Z)', type: 'sem' } } }
  });
  assert.equal(JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, badTime).generateCourseList().length, 0);
  assert.equal(JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, 'not json at all').generateCourseList().length, 0);
  assert.equal(JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, '{}').generateCourseList().length, 0);
});

test('confidence 要求必须有带日期的包装层', () => {
  assert.equal(new JwStudIpParser(WRAPPED_ZERO_BASED).confidence(), 90);
  assert.equal(new JwStudIpParser(RAW_SCHEDULE).confidence(), 0);
  assert.equal(new JwStudIpParser(JSON.stringify({ foo: 'bar' })).confidence(), 0);
  assert.equal(new JwStudIpParser('<html></html>').confidence(), 0);
});

test('splitContent 处理缺编号前缀与缺教师括号', () => {
  assert.deepEqual(studIpSplitContent('Mathe (Prof. X)'), { name: 'Mathe', teacher: 'Prof. X' });
  assert.deepEqual(studIpSplitContent('01-9 Mathe (Prof. X)'), { name: 'Mathe', teacher: 'Prof. X' });
  assert.deepEqual(studIpSplitContent('Mathe'), { name: 'Mathe', teacher: '' });
});

test('extractRooms 合并多个括号组并处理空标题', () => {
  assert.equal(studIpExtractRooms('Vorlesung(Raum A), (Raum B)'), 'Raum A/Raum B');
  assert.equal(studIpExtractRooms('Vorlesung'), '');
  assert.equal(studIpExtractRooms(''), '');
});

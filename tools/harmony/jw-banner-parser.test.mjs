// Ellucian Banner（McGill/Saint Mary's 候选）个人课表解析器：真正执行解析器，不访问任何学校网站。
// 对齐安卓 JwBannerParserTest.kt（PR #579），逐条port全部用例。
// 运行：node --test tools/harmony/jw-banner-parser.test.mjs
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

const { JwBannerParser } = load('jw/JwBannerParser');
const { JwParserRegistry } = load('jw/JwParserRegistry');
const { JwProtocol } = load('jw/JwProtocol');
const { JwSourceCalendar } = load('jw/JwSourceCalendar');
const { jwCourseHasActualTime } = load('jw/JwCourse');

// ─── 固定场景 ────────────────────────────────────────────────────────────

const FIXTURE = `
<html><body>
<table summary="This layout table is used to present the schedule course detail">
  <caption>Introduction to Programming. - COMP 202 - 001</caption>
  <tr><td>202309</td><td>12345</td><td>**Registered** on Aug 15, 2023</td><td>Smith, John</td>
      <td>Standard Letter-Graded</td><td>3.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
</table>
<table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
  <tr><td>10:00 am - 10:50 am</td><td>MWF</td><td>Burnside Hall 1B39</td>
      <td>Sep 04, 2023 - Dec 08, 2023</td><td>Lecture</td><td>Smith, John</td></tr>
</table>

<table summary="This layout table is used to present the schedule course detail">
  <caption>Calculus II. - MATH 141 - 002</caption>
  <tr><td>202309</td><td>23456</td><td>**Registered** on Aug 10, 2023</td><td></td><td></td>
      <td>Lee, Anna</td><td>Standard Letter-Graded</td><td>4.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
</table>
<table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
  <tr><td>1:05 pm - 2:25 pm</td><td>TR</td><td>Leacock 132</td>
      <td>Sep 05, 2023 - Oct 19, 2023</td><td>Lecture</td><td>Lee, Anna</td></tr>
</table>

<table summary="This layout table is used to present the schedule course detail">
  <caption>Organic Chemistry. - CHEM 212 - 001</caption>
  <tr><td>202309</td><td>34567</td><td>Waitlisted on Aug 20, 2023</td><td>Nguyen, T.</td>
      <td>Standard Letter-Graded</td><td>4.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
</table>
<table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
  <tr><td>09:35 am - 10:55 am</td><td>TR</td><td>Otto Maass 10</td>
      <td>Sep 05, 2023 - Dec 07, 2023</td><td>Lecture</td><td>Nguyen, T.</td></tr>
</table>

<table summary="This layout table is used to present the schedule course detail">
  <caption>Independent Study. - HIST 480 - 001</caption>
  <tr><td>202309</td><td>45678</td><td>**Registered** on Aug 18, 2023</td><td>Patel, R.</td>
      <td>Satisfactory/Unsatisfactory</td><td>1.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
</table>
<table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
  <tr><td>TBA</td><td>F</td><td>TBA</td>
      <td>Sep 11, 2023 - Dec 01, 2023</td><td>Independent Study</td><td>Patel, R.</td></tr>
</table>
</body></html>
`;

function course(name, room, teacher, day, startNode, endNode, startWeek, endWeek, startTime, endTime, credit, note) {
  return {
    name, room, teacher, day, startNode, endNode, startWeek, endWeek, type: 0,
    startTime, endTime, credit, note
  };
}

function detail(name, status = '**Registered**') {
  return `<table summary="schedule course detail"><caption>${name} - TEST 100 - 001</caption>
    <tr><td>202309</td><td>12345</td><td>${status}</td><td>Smith</td>
    <td>Standard</td><td>3.000</td><td>Undergraduate</td><td>Campus</td></tr></table>`;
}

function meetings(rows) {
  return `<table summary="scheduled meeting times">${rows}</table>`;
}

const lecture = `<tr><td>10:00 am - 10:50 am</td><td>MWF</td><td>Hall</td>
    <td>Sep 06, 2023 - Sep 12, 2023</td><td>Lecture</td><td></td></tr>`;

// ─── 用例 ───────────────────────────────────────────────────────────────

test('已注册课程按多天拆分并换算相对周次', () => {
  const courses = JwParserRegistry.parserFor(JwProtocol.TYPE_BANNER, FIXTURE).generateCourseList();
  assert.deepEqual(courses, [
    // A: MWF -> 一条拆成三天, Sep 04（周一）起算为内部第 1 周, Dec 08 为第 14 周
    course('Introduction to Programming', 'Burnside Hall 1B39', 'Smith, John', 1, 1, 2, 1, 14, '10:00', '10:50', 3, 'Lecture'),
    course('Introduction to Programming', 'Burnside Hall 1B39', 'Smith, John', 3, 1, 2, 1, 14, '10:00', '10:50', 3, 'Lecture'),
    course('Introduction to Programming', 'Burnside Hall 1B39', 'Smith, John', 5, 1, 2, 1, 14, '10:00', '10:50', 3, 'Lecture'),
    // B: 10 格课程表（含候补字段但本人非候补）, TR -> 两天, pm 时间正确转 24 小时制
    course('Calculus II', 'Leacock 132', 'Lee, Anna', 2, 1, 2, 1, 7, '13:05', '14:25', 4, 'Lecture'),
    course('Calculus II', 'Leacock 132', 'Lee, Anna', 4, 1, 2, 1, 7, '13:05', '14:25', 4, 'Lecture'),
  ]);
});

test('confidence 与 matchedFeatures 要求两张锚点表同时命中', () => {
  const parser = new JwBannerParser(FIXTURE);
  assert.equal(parser.confidence(), 90);
  assert.deepEqual(parser.matchedFeatures(), ['banner:course-detail-table', 'banner:meeting-times-table']);

  const onlyCourseTable = '<table summary="This layout table is used to present the schedule course detail"><caption>X. - Y 1 - 1</caption><tr><td>1</td></tr></table>';
  assert.equal(new JwBannerParser(onlyCourseTable).confidence(), 55);
  assert.equal(new JwBannerParser(onlyCourseTable).generateCourseList().length, 0);

  assert.equal(new JwBannerParser('<html><body>not banner at all</body></html>').confidence(), 0);
});

test('表格 summary 的大小写不影响识别', () => {
  const html = (detail('Science', 'Registered on Aug 01, 2023') + meetings(lecture))
    .replace(/summary="[^"]*"/g, (text) => text.replace(/[a-z]+/g, (word) => word === 'summary' ? word : word.toUpperCase()));
  assert.match(html, /summary="[^"a-z]*SCHEDULED MEETING TIMES[^"a-z]*"/);
  const parser = new JwBannerParser(html);
  assert.equal(parser.confidence(), 90);
  assert.deepEqual(parser.generateCourseList().map((c) => c.day), [1, 3, 5]);
});

test('缺表的课程不会偷走后一门课的行', () => {
  const lab = lecture.replace('MWF', 'T').replace('Hall', 'Lab');
  const html = detail('Missing') + detail('Science') + meetings(lecture + lab);
  const courses = new JwBannerParser(html).generateCourseList();
  assert.deepEqual([...new Set(courses.map((c) => c.name))], ['Science']);
  assert.deepEqual(courses.map((c) => c.room), ['Hall', 'Hall', 'Hall', 'Lab']);
  assert.ok(courses.every((c) => c.teacher === 'Smith'));
});

test('每个星期几按闭区间日期裁剪自己的起止周', () => {
  const courses = new JwBannerParser(detail('Science') + meetings(lecture)).generateCourseList();
  assert.deepEqual(courses.map((c) => [c.day, c.startWeek, c.endWeek]), [[1, 2, 2], [3, 1, 1], [5, 1, 1]]);
});

test('Saint Mary 式候补 Type 列与日在前日期格式', () => {
  const row = `<tr><td>Class</td><td>4:00 pm - 5:15 pm</td><td>TR</td>
      <td>Loyola Academic 273</td><td>03-SEP-2014 - 18-DEC-2014</td>
      <td>Lecture</td><td>Corrigan (P)</td></tr>`;
  const html = detail('Business') + meetings(row);
  assert.equal(JwSourceCalendar.resolveStartDate(html, JwProtocol.TYPE_BANNER, '2020-01-01'), '2014-09-01');
  const courses = new JwBannerParser(html).generateCourseList();
  const tuesday = course('Business', 'Loyola Academic 273', 'Corrigan', 2, 1, 2, 2, 16, '16:00', '17:15', 3, 'Lecture');
  const thursday = course('Business', 'Loyola Academic 273', 'Corrigan', 4, 1, 2, 1, 16, '16:00', '17:15', 3, 'Lecture');
  assert.deepEqual(courses, [tuesday, thursday]);
});

test('单行与合并后的整张课表都受 366 周上限约束', () => {
  // monday = 2023-09-04（周一）；tooLate = monday + 366 周；lastSunday = tooLate 前一天。
  const monday = Date.UTC(2023, 8, 4) / 86400000;
  const fmt = (epoch) => {
    const d = new Date(epoch * 86400000);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return `${months[d.getUTCMonth()]} ${String(d.getUTCDate()).padStart(2, '0')}, ${d.getUTCFullYear()}`;
  };
  const tooLateEpoch = monday + 366 * 7;
  const lastSundayEpoch = tooLateEpoch - 1;
  const tooLate = fmt(tooLateEpoch);
  const lastSunday = fmt(lastSundayEpoch);
  const row = (start, end) => lecture.replace('MWF', 'M').replace('Sep 06, 2023 - Sep 12, 2023', `${start} - ${end}`);
  const valid = row('Sep 04, 2023', lastSunday);
  const invalid = row('Sep 04, 2023', tooLate);
  const html = detail('Science') + meetings(valid + invalid);
  const parsed = new JwBannerParser(html).generateCourseList();
  assert.equal(parsed.length, 1);
  assert.equal(parsed[0].endWeek, 366);
  assert.equal(JwSourceCalendar.resolveStartDate(html, JwProtocol.TYPE_BANNER, ''), '2023-09-04');
  for (const rows of [invalid, valid + row(tooLate, tooLate)]) {
    const rejected = detail('Science') + meetings(rows);
    assert.equal(new JwBannerParser(rejected).generateCourseList().length, 0);
    assert.equal(JwSourceCalendar.resolveStartDate(rejected, JwProtocol.TYPE_BANNER, ''), '');
  }
});

test('逐行读取, 遇到失效的课程详情时重置当前课程', () => {
  const lab = lecture.replace('MWF', 'T').replace('Hall', 'Lab');
  const html = detail('Science', 'Web Registered on Aug 01, 2023') + meetings(lecture + lab) +
    detail('Inactive', 'Pending') + meetings(lab.replace('Lab', 'Other'));
  const courses = new JwBannerParser(html).generateCourseList();
  assert.deepEqual(courses.map((c) => c.room), ['Hall', 'Hall', 'Hall', 'Lab']);
  assert.deepEqual(courses.map((c) => c.day), [1, 3, 5, 2]);
});

test('未注册与无法排课的行在选出第一周前被排除', () => {
  for (const status of ['Pending', 'Not Registered', 'Waitlisted', 'Dropped', '']) {
    assert.equal(
      new JwBannerParser(detail('Pending', status) + meetings(lecture)).generateCourseList().length, 0,
      status
    );
  }
  const early = lecture.replace('Sep 06', 'Aug 01');
  const rows = early.replace('MWF', 'TBA') + early.replace('10:00 am - 10:50 am', 'TBA') +
    early.replace('10:00 am', '13:00 am') + early.replace('10:00 am', '11:00 am') +
    early.replace('Aug 01', 'Feb 30') + lecture.replace('Sep 12', 'Sep 06');
  const courses = new JwBannerParser(detail('Science') + meetings(rows)).generateCourseList();
  assert.equal(courses.length, 1);
  const only = courses[0];
  assert.equal(only.day, 3);
  assert.equal(only.startWeek, 1);
  assert.ok(jwCourseHasActualTime(only));
});

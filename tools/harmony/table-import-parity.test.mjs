// 表格导入与安卓的对照: CSV 判别。直接执行 .ets 源码。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const PARSER = path.join(ROOT, 'entry/src/main/ets/parser/ScheduleParser.ets');

const anything = new Proxy(function () {}, {
  get: (_t, p) => (p === Symbol.toPrimitive ? () => '' : p === 'then' ? undefined : anything),
  apply: () => anything, construct: () => anything
});
globalThis.AppStorage ??= { get: () => undefined, setOrCreate: () => {}, set: () => {} };

const cache = new Map();
function load(file) {
  const filename = file.endsWith('.ets') ? file : `${file}.ets`;
  if (cache.has(filename)) return cache.get(filename).exports;
  const module = { exports: {} };
  cache.set(filename, module);
  const js = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const context = { resourceManager: { getStringByNameSync: (k, ...a) => [k, ...a].join(':') } };
  const req = (s) => {
    if (/AppPrefs$/.test(s)) return { prefsContextOrNull: () => context };
    if (/database\//.test(s)) return anything;
    return s.startsWith('.') ? load(path.resolve(path.dirname(filename), s)) : anything;
  };
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename })(req, module, module.exports);
  return module.exports;
}
const parse = (text) => load(PARSER).parseSchedule(text, 1, '#FF0000');

test('CSV 表头没有教师列也能识别, 教师留空', () => {
  const result = parse('课程名,教室,星期,节次,周次\n数学,A101,1,1-2,1-16\n英语,B202,周三,3-4,"1-8,10-16"');
  assert.deepEqual(result.courses.map((c) => [c.courseName, c.teacher, c.room, c.day, c.startNode, c.step, c.startWeek, c.endWeek]), [
    ['数学', '', 'A101', 1, 1, 2, 1, 16],
    ['英语', '', 'B202', 3, 3, 2, 1, 8],
    ['英语', '', 'B202', 3, 3, 2, 10, 16]
  ]);
  assert.equal(parse('course,room,day,node,weeks\nMath,A101,Mon,1-2,1-16').courses[0].courseName, 'Math');
});

test('分号与全角分隔的 CSV 没有教师列也能识别', () => {
  for (const d of [';', '；', '，']) {
    const result = parse(['课程名', '教室', '星期', '节次', '周次'].join(d) + '\n' + ['数学', 'A101', '1', '1-2', '1-16'].join(d));
    assert.deepEqual([result.courses[0].courseName, result.courses[0].teacher, result.courses[0].room], ['数学', '', 'A101'], d);
  }
});

test('CSV 有教师列而缺星期列时, 说明缺的是星期列', () => {
  assert.throws(() => parse('课程名,教师,节次,周数\n数学,张三,1-2,1-16'), /parse_err_csv_no_day/);
});

test('首行是带全角标点的说明文字时仍按纯文本解析', () => {
  const rows = '\n数学\t张三\tA101\t1\t1-2\t1-16\t0\n英语\t李四\tB202\t2\t3-4\t1-16\t0';
  for (const intro of ['我的课程表，星期一到星期五', '课程安排；教师见下', '我的课程表，星期和周次如下',
    '课程表；星期一至星期五；周次1-16', '课程表，每行依次为星期，节次，周次', '课程表，节次见下，周次1-16']) {
    const result = parse(intro + rows);
    assert.deepEqual(result.courses.map((c) => c.courseName), ['数学', '英语'], intro);
  }
  // 课程行自己也用全角逗号分隔; 首行引号没有闭合; 格数碰巧相同但缺节次列
  for (const intro of ['我的课程表，星期和周次如下', '课程表，每行依次为星期，节次，周次', '"课程表，星期，节次，周次',
    '我的课程表，星期和周次如下，2026，秋季，共一门，供参考，谢谢']) {
    const inline = parse(intro + '\n数学，张三，A101，1，1-2，1-16，0');
    assert.deepEqual(inline.courses.map((c) => [c.courseName, c.teacher]), [['数学', '张三']], intro);
  }
});

test('首行有半角逗号和课程二字, 但没有教师和星期时仍按纯文本解析', () => {
  const result = parse('我的课程表, 2026 秋\n数学\t张三\tA101\t1\t1-2\t1-16\t0');
  assert.deepEqual(result.courses.map((c) => c.courseName), ['数学']);
});

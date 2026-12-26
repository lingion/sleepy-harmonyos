// 导入前的重叠提示: 哪些天会超过两层。执行真实 .ets 源码, 界面接线核对源码结构。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = path.join(ROOT, 'entry/src/main/ets');
const anySystem = new Proxy({}, { get: () => ({}) });

const cache = new Map();
function load(abs) {
  const file = abs.endsWith('.ets') ? abs : `${abs}.ets`;
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  // 数据库与仓库层牵出整套界面依赖, 这里用不到
  const req = (s) => (s.startsWith('.') && !/ScheduleRepository$|SleepyDatabase$/.test(s)
    ? load(path.resolve(path.dirname(file), s)) : anySystem);
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`, { filename: file })(req, module, module.exports);
  return module.exports;
}
const at = (rel) => load(path.join(ETS, rel));

const { CourseEntity } = at('model/ScheduleData.ets');
const { daysWithHiddenLayers } = at('components/ConflictLayout.ets');
const { newlyOverlappedDays } = at('utils/ImportApplier.ets');

const course = (name, day, extra = {}) => new CourseEntity({
  courseName: name, day, startNode: 1, step: 2, startWeek: 1, endWeek: 16, ...extra,
});
const three = (day, extra = [{}, {}, {}]) => extra.map((e, i) => course(`课${day}-${i}`, day, e));

test('超过两层的星期按升序列出, 课程没有 id 也能算', () => {
  const courses = [...three(5), ...three(2), course('两层', 3), course('两层', 3)];
  assert.deepEqual([...daysWithHiddenLayers(courses, '')], [2, 5]);
  assert.deepEqual(courses.map((c) => c.id), courses.map(() => 0), '不改传入的课程');
});

test('周次错开的课不算叠在一起', () => {
  assert.deepEqual([...daysWithHiddenLayers(three(1, [{ type: 1 }, { type: 2 }, {}]), '')], []);
  assert.deepEqual([...daysWithHiddenLayers(three(1, [{ endWeek: 4 }, { startWeek: 5 }, {}]), '')], []);
  // 只有后半学期的某个指定周三门同时出现
  const picked = { type: 3, selectedWeeks: '1,9' };
  assert.deepEqual([...daysWithHiddenLayers(three(1, [picked, picked, picked]), '')], [1]);
  assert.deepEqual([...daysWithHiddenLayers(three(1, [{ type: 2 }, { type: 2 }, { type: 2 }]), '')], [1]);
});

const preview = () => ({
  courses: [course('F', 1), course('G', 3), course('H', 5), course('I', 5), course('J', 5)],
  existingCourses: [...three(1), course('甲', 3), course('乙', 3)],
  effectiveTimeJson: '',
});

test('追加时只列这次导入新造成的星期, 并跟随追加冲突开关', () => {
  assert.deepEqual([...newlyOverlappedDays(preview(), true, true)], [3, 5]);
  assert.deepEqual([...newlyOverlappedDays(preview(), false, true)], [5]);
});

test('不与现有课程比较时只看导入内容', () => {
  assert.deepEqual([...newlyOverlappedDays(preview(), false, false)], [5]);
});

test('重叠卡位置与安卓一致: 预览框在提示之后, 确认框在丢弃行与提示之间; 六种语言文案齐全', () => {
  const sheet = fs.readFileSync(path.join(ETS, 'components/ImportSheet.ets'), 'utf8');
  const between = (from, to) => sheet.slice(sheet.indexOf(from), sheet.indexOf(to, sheet.indexOf(from)));
  assert.match(between('  PreviewTextContent() {', 'onExportDiagnostics'),
    /import_warnings_title[\s\S]*this\.OverlapNoticeCard\(false\)/);
  assert.match(between('  ConfirmTextContent() {', 'sourceMetadata()'),
    /droppedLines[\s\S]*this\.OverlapNoticeCard\(true\)[\s\S]*this\.preview!\.warnings/);
  assert.match(sheet, /newlyOverlappedDays\(p, this\.appendConflictsToggle,\s*p\.targetTableId !== 0 && !this\.replaceCurrentToggle\)/);
  assert.match(sheet, /daysWithHiddenLayers\(p\.courses, /);
  for (const locale of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const file = path.join(ROOT, `entry/src/main/resources/${locale}/element/string.json`);
    const names = new Map(JSON.parse(fs.readFileSync(file, 'utf8')).string.map((s) => [s.name, s.value]));
    for (const key of ['import_overlap_title', 'import_overlap_body', 'course_detail_name_separator']) {
      assert.ok(names.get(key), `${locale} 缺 ${key}`);
    }
  }
});

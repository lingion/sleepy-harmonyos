// 导入草稿续做行为测试：真实执行编解码器与页面方法，数据库、路由和系统组件用假对象。
// 不能代替真机验证。运行：node --test tools/harmony/jw-import-draft-parity.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const root = new URL('../../', import.meta.url).pathname;
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = path.join(root, 'entry/src/main/ets');
const read = (file) => fs.readFileSync(path.join(ETS, file), 'utf8');
const compile = (code) => ts.transpileModule(code, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
}).outputText;

const cache = new Map();
function load(relative) {
  // 系统组件在电脑上不存在，这里只给空壳。
  if (relative.startsWith('@')) return new Proxy({}, { get: () => ({}) });
  const filename = path.resolve(ETS, relative);
  const file = filename.endsWith('.ets') ? filename : `${filename}.ets`;
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  vm.runInThisContext(`(function(require,module,exports){${compile(fs.readFileSync(file, 'utf8'))}\n})`, { filename: file })(
    (name) => load(name.startsWith('@') ? name : path.resolve(path.dirname(file), name)), module, module.exports);
  return module.exports;
}

const { JwImportDraftCodec, DRAFT_PHASE_CONFIGURE_CONFIRM } = load('jw/JwImportDraft');
const { createJwSchoolInfo } = load('jw/JwSchoolInfo');
const school = createJwSchoolInfo('A', '甲校', 'https://jw.example/', 'wisedu', 'supported');

function snapshot(overrides = {}) {
  return Object.assign({
    school, courses: [], periods: [], termStartDate: '2026-09-07', tableName: '课表', smartConfigJson: '',
    phase: DRAFT_PHASE_CONFIGURE_CONFIRM, termWeekCount: 20, datedCourseOrigin: '', importSourceJson: '',
    selectedSgAdapterId: '', termWeekText: '20', comboScheduleJson: '', targetTableId: 0
  }, overrides);
}

// ─── 编解码 ───────────────────────────────────────────────

test('只填一半或先后颠倒的节次时间随草稿原样保留，节号非法仍整体拒绝', () => {
  const periods = [
    { node: 1, start: '08:00', end: '' },
    { node: 2, start: '', end: '09:40' },
    { node: 3, start: '11:00', end: '10:00' },
    { node: 4, start: '8:', end: '' }
  ];
  const decoded = JwImportDraftCodec.fromJson(JwImportDraftCodec.toJson(snapshot({ periods })));
  assert.deepEqual(decoded?.periods, periods);
  assert.equal(JwImportDraftCodec.fromJson(
    JwImportDraftCodec.toJson(snapshot({ periods: [{ node: 0, start: '08:00', end: '08:45' }] }))), null);
});

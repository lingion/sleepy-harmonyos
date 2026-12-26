// 外部文件或分享文字导入: 先问新建还是追加。执行真实 .ets 源码, 界面接线核对源码结构。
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
const sheet = fs.readFileSync(path.join(ETS, 'components/ImportSheet.ets'), 'utf8');

const applier = (() => {
  const module = { exports: {} };
  const js = ts.transpileModule(fs.readFileSync(path.join(ETS, 'utils/ImportApplier.ets'), 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${js}\n})`)(() => ({}), module, module.exports);
  return module.exports;
})();

const repoOf = (tables, defaultId = null) => ({
  getTable: async (id) => tables.find((t) => t.id === id) ?? null,
  getDefaultTable: async () => tables.find((t) => t.id === defaultId) ?? null,
  getAllTables: async () => tables,
});
const A = { id: 1, name: '甲' };
const B = { id: 2, name: '乙' };

test('追加目标: 当前选中的课表, 否则默认课表, 再否则课表页会显示的第一张', async () => {
  const pick = applier.externalAppendTarget;
  assert.equal((await pick(repoOf([A, B], 1), 2)).id, 2);
  assert.equal((await pick(repoOf([A, B], 2), 99)).id, 2);
  assert.equal((await pick(repoOf([A, B], 2), null)).id, 2);
  assert.equal((await pick(repoOf([A, B]), null)).id, 1);
  assert.equal(await pick(repoOf([]), 5), null);
});

/** 把 ImportSheet 里接收解析结果的几个方法拼成类直接执行 */
function sheetPage(tables, adding = false) {
  const from = sheet.indexOf('private addingToTable(');
  const to = sheet.indexOf('   * 勾选确认');
  assert.ok(from > 0 && to > from);
  const methods = sheet.slice(from, sheet.lastIndexOf('/**', to));
  const code = ts.transpileModule(`class Sheet { ${methods} }`, { compilerOptions: { target: ts.ScriptTarget.ES2022 } }).outputText;
  const Sheet = new Function('externalAppendTarget', 'getCurrentTableId', 'ScheduleRepository', 'SleepyDatabase', 'getContext', '$r',
    `${code}; return Sheet;`)(
    applier.externalAppendTarget, () => 2, class { constructor() { return repoOf(tables, 1); } },
    { init: async () => ({}) }, () => ({ resourceManager: { getStringSync: (k) => k } }), (k) => ({ id: k }));
  const page = new Sheet();
  Object.assign(page, {
    addingCourses: adding, appendTableId: 0, externalStaged: null, externalTarget: null,
    pendingSelection: null, pendingSelectionCourses: [], showCourseSelection: false, errorMsg: '', committed: [],
  });
  page.commitPreview = async (r) => { page.committed.push(r); };
  return page;
}
const parsed = () => ({ courses: [{ courseName: '英语' }] });

test('有课表时先问, 取消什么也不导入', async () => {
  const page = sheetPage([A, B]);
  await page.acceptExternalPreview(parsed());
  assert.equal(page.externalTarget.id, 2);
  page.dismissExternalTarget();
  assert.deepEqual([page.externalTarget, page.externalStaged, page.committed.length, page.showCourseSelection], [null, null, 0, false]);
});

test('选追加: 先勾选课程, 写入目标是当前课表', async () => {
  const page = sheetPage([A, B]);
  const result = parsed();
  await page.acceptExternalPreview(result);
  await page.chooseExternal(true);
  assert.equal(page.appendTableId, 2);
  assert.equal(page.showCourseSelection, true);
  assert.equal(page.pendingSelection, result);
  assert.equal(page.externalTarget, null);
});

test('选新建: 直接进新建确认框, 不碰现有课表', async () => {
  const page = sheetPage([A, B]);
  await page.acceptExternalPreview(parsed());
  await page.chooseExternal(false);
  assert.deepEqual([page.appendTableId, page.committed.length, page.showCourseSelection], [0, 1, false]);
});

test('没有课表、没有课程或在加课页时不问', async () => {
  const none = sheetPage([]);
  await none.acceptExternalPreview(parsed());
  assert.deepEqual([none.externalTarget, none.committed.length], [null, 1]);
  const periodOnly = sheetPage([A]);
  await periodOnly.acceptExternalPreview({ courses: [] });
  assert.deepEqual([periodOnly.externalTarget, periodOnly.committed.length], [null, 1]);
  const adding = sheetPage([A], true);
  await adding.acceptExternalPreview(parsed());
  assert.deepEqual([adding.externalTarget, adding.showCourseSelection], [null, true]);
});

test('只有外部内容入口会问; 返回键、预览目标和弹窗分派跟随选择', () => {
  assert.equal(sheet.match(/this\.buildPreview\(this\.externalText, true\)/g)?.length, 2);
  assert.match(sheet, /if \(external\) \{\s*await this\.acceptExternalPreview\(result\);/);
  assert.match(sheet, /if \(this\.externalTarget !== null\) \{\s*this\.dismissExternalTarget\(\);\s*return true;/);
  assert.match(sheet, /const targetTableId: number = this\.appendTableId > 0 \? this\.appendTableId : this\.targetTableId;/);
  assert.match(sheet, /else if \(this\.replaceDecision !== null \|\| \(!this\.addingCourses && this\.preview!\.targetTableId === 0\)\) \{\s*this\.ConfirmDialog\(\);/);
  assert.match(sheet, /if \(this\.externalTarget !== null\) \{ this\.ExternalImportTargetDialog\(\); \}/);
});

test('询问框三个按钮: 新建、追加(非危险)、取消, 六种语言文案齐全', () => {
  const at = sheet.indexOf('  ExternalTargetActions() {');
  const actions = sheet.slice(at, sheet.indexOf('@Builder', at));
  assert.match(actions, /create_table_title[\s\S]*chooseExternal\(false\)/);
  assert.match(actions, /thirdText:[\s\S]*import_external_append[\s\S]*chooseExternal\(true\)/);
  assert.match(actions, /app\.string\.cancel[\s\S]*dismissExternalTarget\(\)/);
  assert.doesNotMatch(actions, /[dD]estructive/);
  for (const locale of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const file = path.join(ROOT, `entry/src/main/resources/${locale}/element/string.json`);
    const names = new Map(JSON.parse(fs.readFileSync(file, 'utf8')).string.map((s) => [s.name, s.value]));
    for (const key of ['import_external_title', 'import_external_body', 'import_external_append']) {
      assert.ok(names.get(key), `${locale} 缺 ${key}`);
    }
  }
});

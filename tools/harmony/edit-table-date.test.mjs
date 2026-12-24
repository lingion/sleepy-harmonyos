// 编辑课表的开学日期: 只看格式会放过 2026-02-30, 之后的周次推算会悄悄进位到 3 月。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

const js = ts.transpileModule(fs.readFileSync('entry/src/main/ets/utils/DateUtils.ets', 'utf8'), {
  compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
}).outputText;
const module = { exports: {} };
vm.runInThisContext(`(function(require,module,exports){${js}\n})`)(() => ({}), module, module.exports);
const { isValidIsoDate } = module.exports;

test('只接受日历上真实存在的 yyyy-MM-dd', () => {
  for (const ok of ['2026-09-07', '2028-02-29', '2026-12-31']) {
    assert.equal(isValidIsoDate(ok), true, ok);
  }
  for (const bad of ['2026-02-30', '2026-02-29', '2026-13-01', '2026-00-10', '2026-04-31', '2026-9-7', '', 'abcd-ef-gh']) {
    assert.equal(isValidIsoDate(bad), false, bad);
  }
});

test('编辑课表保存前走同一个校验', () => {
  const page = fs.readFileSync('entry/src/main/ets/pages/EditTablePage.ets', 'utf8');
  assert.match(page, /if \(!DateUtils\.isValidIsoDate\(this\.startDate\)\)/);
});

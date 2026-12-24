// 加课与编辑课页离开前的未保存修改确认。直接执行页面里的方法体, 不依赖真机。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

const ROOT = new URL('../../entry/src/main/ets/', import.meta.url);
const src = (p) => fs.readFileSync(new URL(p, ROOT), 'utf8').replace(/\r\n/g, '\n');
const page = src('pages/AddCoursePage.ets');

/** 按两格缩进的收尾花括号截取方法体 */
function method(signature) {
  const at = page.indexOf(signature);
  assert.ok(at >= 0, `找不到 ${signature}`);
  return page.slice(page.indexOf('{', at), page.indexOf('\n  }', at) + 4);
}
function compile(signature, params = '') {
  const js = ts.transpileModule(`function fn(${params}) ${method(signature)}`,
    { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  return vm.runInNewContext(`${js}; fn`, {});
}
function harness(patch = {}) {
  const log = [];
  const self = { saving: false, leaving: false, hasChanges: false, showDiscardDialog: false, saveErrorMessage: '',
    showDeleteDialog: false, slotEditNode: -1, newSlotBlockId: -1, edgePickTargetBlockId: -1,
    pendingGroupColorHex: null, showColorPicker: false, leavePage() { log.push('leave'); }, ...patch };
  return { self, log };
}

test('没有改动时返回直接离开, 不弹框', () => {
  const { self, log } = harness();
  compile('  private requestLeave()').call(self);
  assert.deepEqual(log, ['leave']);
  assert.equal(self.showDiscardDialog, false);
  assert.equal(compile('  onBackPress()').call(self), false);
});

test('有改动时顶栏返回与系统返回都先弹框; 弹框打开时返回键只关框', () => {
  const top = harness({ hasChanges: true });
  compile('  private requestLeave()').call(top.self);
  assert.deepEqual(top.log, []);
  assert.equal(top.self.showDiscardDialog, true);

  const { self, log } = harness({ hasChanges: true });
  const back = compile('  onBackPress()');
  assert.equal(back.call(self), true);
  assert.equal(self.showDiscardDialog, true);
  assert.equal(back.call(self), true);
  assert.equal(self.showDiscardDialog, false);
  assert.deepEqual(log, []);
});

test('有改动且别的弹窗打开时, 返回键先关那个弹窗', () => {
  const { self } = harness({ hasChanges: true, showColorPicker: true });
  assert.equal(compile('  onBackPress()').call(self), true);
  assert.equal(self.showColorPicker, false);
  assert.equal(self.showDiscardDialog, false);
});

test('确认放弃后离开', () => {
  const { self, log } = harness({ hasChanges: true, showDiscardDialog: true });
  compile('  private discardAndLeave()').call(self);
  assert.equal(self.showDiscardDialog, false);
  assert.deepEqual(log, ['leave']);
});

test('两个顶栏返回按钮都走确认入口, 弹框有挂载', () => {
  assert.equal(page.match(/\.onClick\(\(\) => \{ this\.requestLeave\(\); \}\)/g)?.length, 2);
  assert.match(page, /if \(this\.showDiscardDialog\) \{\s*this\.DiscardChangesDialog\(\);/);
  for (const key of ['pg_discard_changes', 'pg_discard_confirm_body', 'pg_discard']) {
    assert.ok(page.includes(`$r('app.string.${key}')`), key);
  }
});

test('槽位时间编辑与组色确认计入改动, 折叠开合与同值回填不计', () => {
  assert.equal(page.match(/\/\/ 同节点旧编辑项覆盖 \(最新一次编辑为准\)\n\s*this\.hasChanges = true;/g)?.length, 2);
  assert.equal(page.match(/this\.draftGroupColorHex = this\.pendingGroupColorHex;\n\s*this\.hasChanges = true;/g)?.length, 2);
  assert.doesNotMatch(method('  private toggleIrregularExpanded('), /updateMeetingBlock|hasChanges/);
  const field = src('components/SleepyFilledTextField.ets');
  assert.equal(field.match(/if \(v === this\.value\) return;\n\s*this\.value = v;/g)?.length, 2);
});

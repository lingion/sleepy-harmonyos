// 保存前的询问弹窗: 每一问都有「返回检查」, 选它、点弹窗外都当作取消, 其余按钮的序号不能错位。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

const FILE = 'entry/src/main/ets/utils/OccurrenceSaveDialogs.ets';
const js = ts.transpileModule(fs.readFileSync(FILE, 'utf8'), {
  compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
}).outputText;
const context = { resourceManager: { getStringSync: r => String(r) } };

function load(answers) {
  const shown = [];
  const mods = {
    '@kit.ArkUI': { promptAction: { showDialog: async o => {
      shown.push(o.buttons.map(b => b.text));
      const next = answers.shift();
      if (next === 'outside') throw new Error('cancel');
      return { index: next };
    } } },
    './DateUtils': { currentWeek: () => 3, semesterStatus: () => 1, SemesterStatus: { IN_RANGE: 1 } },
    '../model/CourseOccurrence': { CourseOccurrences: {
      atDate: (_c, date) => ({ placedOn: date }), without: () => [] } },
    '../theme/Theme': { colors: () => ({ primary: '#112233' }), STORAGE_KEY_IS_DARK: 'k' }
  };
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports,$r,AppStorage){${js}\n})`)(
    id => mods[id] ?? {}, module, module.exports, k => k.replace('app.string.', ''), { get: () => false });
  return { api: module.exports.OccurrenceSaveDialogs, shown };
}
const table = { startDate: '2026-09-07', maxWeek: 20 };
// 2026-09-26 是周六: 补 2026-09-25 的课
const draft = { courseName: '高数', day: 6, fixedDate: null, inWeek: () => true };
const transfer = { sourceDate: '2026-09-25', targetDate: '2026-09-26' };
const run = async answers => {
  const { api, shown } = load(answers);
  return { result: await api.destinations(context, [draft], table, [transfer]), shown };
};

test('补课日: 随调休落到原日期, 直接安排再确认一次后落到当天', async () => {
  assert.deepEqual((await run([1])).result, [{ placedOn: '2026-09-25' }]);
  const direct = await run([2, 1]);
  assert.deepEqual(direct.result, [{ placedOn: '2026-09-26' }]);
  assert.deepEqual(direct.shown, [
    ['conflict_detail_go_back', 'occurrence_follow_transfer', 'occurrence_direct'],
    ['conflict_detail_go_back', 'occurrence_direct_anyway']
  ]);
});

test('每一问选返回检查或点弹窗外都取消保存', async () => {
  for (const answers of [[0], ['outside'], [2, 0], [2, 'outside']]) {
    assert.equal((await run([...answers])).result, null, JSON.stringify(answers));
  }
});

test('冲突明细: 只有点仍要保存才放行, 没有冲突不打扰', async () => {
  for (const [answer, expected] of [[1, true], [0, false], ['outside', false]]) {
    const { api, shown } = load([answer]);
    assert.equal(await api.confirmConflicts(context, ['周二 第3节']), expected);
    assert.deepEqual(shown, [['conflict_detail_go_back', 'conflict_detail_save_anyway']]);
  }
  const { api, shown } = load([]);
  assert.equal(await api.confirmConflicts(context, []), true);
  assert.equal(shown.length, 0);
});

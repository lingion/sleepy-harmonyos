// 状态栏文字颜色与窗口底色必须跟随应用主题, 不能停在系统深浅
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import ts from 'typescript';

const read = f => fs.readFileSync(`entry/src/main/ets/${f}`, 'utf8');
const run = (code, require) => {
  const exports = {};
  const js = ts.transpileModule(code, { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS } }).outputText;
  new Function('require', 'exports', js)(require, exports);
  return exports;
};

test('主题每次变化都重设状态栏与窗口底色, 窗口销毁后停止', () => {
  const ctx = { isDark: false };
  let listener = null;
  const calls = [];
  const sync = run(read('utils/SystemBarSync.ets'), id => id === '@kit.ArkUI' ? {} : {
    SleepyThemeContext: ctx, colors: d => ({ background: d ? '#111111' : '#EEEEEE' }), setThemeAppliedListener: l => { listener = l; }
  });
  sync.startSystemBarSync({
    setWindowSystemBarProperties: p => { calls.push(p.statusBarContentColor); return Promise.resolve(); },
    setWindowBackgroundColor: c => calls.push(c)
  });
  ctx.isDark = true;
  listener();
  assert.deepEqual(calls, ['#FF000000', '#EEEEEE', '#FFFFFFFF', '#111111']);
  sync.stopSystemBarSync();
  assert.equal(listener, null);
});

test('切主题与改自定义主题都会通知, 主窗口加载后才登记', () => {
  const theme = read('theme/Theme.ets');
  for (const name of ['static fromPrefs(', 'static customThemeEdited(']) {
    const at = theme.indexOf(name);
    assert.ok(at > 0, name);
    assert.match(theme.slice(at, theme.indexOf('\n  }\n', at)), /themeAppliedListener\(\)/, name);
  }
  const ability = read('entryability/EntryAbility.ets');
  assert.ok(ability.indexOf('startSystemBarSync(windowStage') > ability.indexOf("loadContent('pages/MainPage'"));
  assert.match(ability, /onWindowStageDestroy\(\): void \{\s*stopSystemBarSync\(\);/);
});

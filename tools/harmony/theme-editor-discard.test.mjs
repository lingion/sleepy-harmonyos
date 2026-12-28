// 自定义主题编辑器离开前的未保存修改确认。直接执行页面里的方法体, 不依赖真机。
import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

const ROOT = new URL('../../entry/src/main/ets/', import.meta.url);
const page = fs.readFileSync(new URL('pages/CustomThemeEditorPage.ets', ROOT), 'utf8').replace(/\r\n/g, '\n');

/** 按两格缩进的收尾花括号截取整个方法 */
function method(head) {
  const at = page.indexOf(head);
  assert.ok(at >= 0, `找不到 ${head}`);
  return page.slice(at, page.indexOf('\n  }\n', at) + 4);
}

const STORED = { id: 'a', name: '海', primary: '#112233', secondary: '#445566', tertiary: '#778899',
  surfaceHue: 200, surfaceChroma: 6, createdAt: 100 };

/** 走一遍真实的进页流程, 得到一个刚打开的编辑器 */
async function open(params = {}) {
  const body = ['  async aboutToAppear(', '  private currentDraft(', '  private isDirty(', '  private requestBack(',
    '  onBackPress('].map(method).join('\n');
  const log = [];
  const sandbox = {
    router: { getParams: () => params, back: () => { log.push('back'); } },
    AppPrefs: { init: async () => {}, getThemeKey: () => 'default' },
    SleepyThemeContext: { fromPrefs() {} },
    getContext: () => ({ resourceManager: { getStringSync: (_id, n) => `主题 ${n}` } }),
    $r: () => ({ id: 1 }),
    getCustomThemeById: () => Object.assign({}, STORED),
    loadCustomThemes: () => [],
    DEFAULT_PRIMARY: '#7C4DFF', DEFAULT_SECONDARY: '#546E7A', DEFAULT_TERTIARY: '#EF6C00',
    DEFAULT_SURFACE_HUE: 265, DEFAULT_SURFACE_CHROMA: 8, console
  };
  const js = ts.transpileModule(`class Editor {\n${body}\n}`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
  const Editor = vm.runInNewContext(`${js}; Editor`, sandbox);
  const self = new Editor();
  Object.assign(self, { pickingRole: '', showDeleteConfirm: false, showDiscardConfirm: false, initialDraft: null });
  await self.aboutToAppear();
  return { self, log };
}

for (const [label, params] of [['新建', {}], ['编辑既有主题', { editingId: 'a' }]]) {
  test(`${label}时没有改动, 两条返回路径都直接离开`, async () => {
    const { self, log } = await open(params);
    assert.equal(self.onBackPress(), false);
    self.requestBack();
    assert.deepEqual(log, ['back']);
    assert.equal(self.showDiscardConfirm, false);
  });
}

test('改过任一项后两条返回路径都先确认, 确认框打开时返回键只关框', async () => {
  const changes = { draftName: '山', draftPrimary: '#000001', draftSecondary: '#000002', draftTertiary: '#000003',
    draftSurfaceHue: 1, draftSurfaceChroma: 4 };
  for (const [field, value] of Object.entries(changes)) {
    const { self, log } = await open({ editingId: 'a' });
    self[field] = value;
    self.requestBack();
    assert.equal(self.showDiscardConfirm, true, field);
    assert.equal(self.onBackPress(), true);
    assert.equal(self.showDiscardConfirm, false);
    assert.equal(self.onBackPress(), true);
    assert.equal(self.showDiscardConfirm, true);
    assert.deepEqual(log, []);
  }
});

test('改回原值视为没有改动; 取色器打开时返回键先关取色器', async () => {
  const { self } = await open({ editingId: 'a' });
  self.draftName = '山';
  self.pickingRole = 'primary';
  assert.equal(self.onBackPress(), true);
  assert.equal(self.pickingRole, '');
  assert.equal(self.showDiscardConfirm, false);
  self.draftName = STORED.name;
  assert.equal(self.onBackPress(), false);
});

test('顶栏返回走确认入口, 确认框有挂载, 放弃即离开', () => {
  assert.match(page, /onBack: \(\): void => \{ this\.requestBack\(\); \}/);
  assert.match(page, /if \(this\.showDiscardConfirm\) \{\s*this\.DiscardConfirmDialog\(\);/);
  for (const key of ['theme_editor_discard_title', 'theme_editor_discard_body', 'theme_editor_discard_action']) {
    assert.ok(page.includes(`$r('app.string.${key}')`), key);
  }
  assert.equal(page.match(/onConfirm: \(\): void => \{ this\.showDiscardConfirm = false; router\.back\(\); \}/g)?.length, 2);
});

test('放弃确认文案六种语言与安卓一致', () => {
  const android = process.env.SLEEPY_ANDROID_ROOT;
  const dirs = { base: 'values', en_US: 'values-en', zh_CN: 'values', zh_TW: 'values-zh-rTW', es_ES: 'values-es', ja_JP: 'values-ja' };
  for (const [locale, dir] of Object.entries(dirs)) {
    const json = JSON.parse(fs.readFileSync(new URL(`../resources/${locale}/element/string.json`, ROOT), 'utf8'));
    const xml = execFileSync('git', ['-C', android, 'show', `github/main:app/src/main/res/${dir}/strings.xml`],
      { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
    for (const key of ['theme_editor_discard_title', 'theme_editor_discard_body', 'theme_editor_discard_action']) {
      const want = xml.match(new RegExp(`<string name="${key}"[^>]*>([\\s\\S]*?)</string>`))[1].replace(/\\'/g, "'");
      assert.equal(json.string.find((s) => s.name === key)?.value, want, `${locale} ${key}`);
    }
  }
});

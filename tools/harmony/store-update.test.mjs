// 检查更新走应用市场, 不查 Android 仓库 (两端版本号不同步, APK 也装不上)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const ts = createRequire(import.meta.url)(process.env.TYPESCRIPT_PATH
  ?? '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript');
const ETS = path.join(ROOT, 'entry/src/main/ets');
const read = (f) => fs.readFileSync(path.join(ETS, f), 'utf8');

/** 用假的应用市场接口真实执行 UpdateNotifier */
function load({ check, show, enabled = true, dismissed = '' }) {
  const store = new Map(); const toasts = []; const calls = { check: 0, show: 0 }; const prefs = { dismissed };
  const mods = {
    '@kit.ArkUI': { promptAction: { showToast: (o) => toasts.push(o.message) } },
    '@kit.AbilityKit': {},
    '@kit.StoreKit': { updateManager: {
      UpdateAvailableCode: { LATER_VERSION_EXIST: 1, LATER_VERSION_NOT_EXIST: 0 },
      ShowUpdateResultCode: { SHOW_DIALOG_SUCCESS: 0, SHOW_DIALOG_FAILURE: 1 },
      checkAppUpdate: async () => { calls.check += 1; return check(); },
      showUpdateDialog: async () => { calls.show += 1; return show(); },
    } },
    './AppPrefs': {
      isUpdateCheckEnabled: () => enabled, readPref: () => prefs.dismissed,
      writePref: (_c, _k, v) => { prefs.dismissed = v; }, KEY_UPDATE_NOTICE_DISMISSED_VERSION: 'k',
    },
  };
  const js = ts.transpileModule(read('utils/UpdateNotifier.ets'), { compilerOptions: { module: ts.ModuleKind.CommonJS, target: 'ES2022' } }).outputText;
  const exports = {};
  vm.runInNewContext(js, { exports, console: { error() {} }, $r: (k) => k, AppStorage: { setOrCreate: (k, v) => store.set(k, v) },
    require: (m) => { assert.ok(mods[m], m); return mods[m]; } });
  const ctx = { resourceManager: { getStringSync: (k) => k } };
  return { api: exports, ctx, store, toasts, calls, prefs };
}
const NOTICE = 'sleepy_update_notice_visible';

test('应用市场有新版才提醒, 忽略过的版本不再提醒', async () => {
  const has = load({ check: () => ({ updateAvailable: 1, versionName: '1.1.0.3' }) });
  await has.api.maybeCheckOnStart(has.ctx);
  assert.equal(has.store.get('sleepy_update_available_version'), '1.1.0.3');
  assert.equal(has.store.get(NOTICE), true);
  has.api.dismissUpdateNotice(has.ctx, '1.1.0.3');
  await has.api.maybeCheckOnStart(has.ctx);
  assert.equal(has.store.get(NOTICE), false);

  const none = load({ check: () => ({ updateAvailable: 0, versionName: '1.1.0.2' }) });
  await none.api.maybeCheckOnStart(none.ctx);
  assert.equal(none.store.size, 0);
});

test('新版没带版本名时仍算有新版', async () => {
  const t = load({ check: () => ({ updateAvailable: 1, versionCode: 10104 }) });
  assert.equal(await t.api.checkStoreUpdate(t.ctx), '10104');
});

test('关掉自动检查后不查应用市场', async () => {
  const t = load({ enabled: false, check: () => { throw new Error('不该调用'); } });
  await t.api.maybeCheckOnStart(t.ctx);
  assert.equal(t.calls.check, 0);
});

test('更新弹窗打不开时有提示, 打开了不提示', async () => {
  for (const show of [() => 1, () => { throw new Error('x'); }]) {
    const t = load({ show });
    await t.api.showStoreUpdate(t.ctx);
    assert.deepEqual(t.toasts, ['app.string.about_update_store_failed']);
  }
  const ok = load({ show: () => 0 });
  await ok.api.showStoreUpdate(ok.ctx);
  assert.equal(ok.toasts.length, 0);
});

test('全仓不再查 Android 仓库的发布页, 文案也不提', () => {
  for (const f of fs.readdirSync(ETS, { recursive: true }).filter((x) => x.endsWith('.ets'))) {
    assert.doesNotMatch(read(f), /lingion\/sleepy\/releases/, f);
  }
  for (const l of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const s = new Map(JSON.parse(fs.readFileSync(path.join(ROOT, `entry/src/main/resources/${l}/element/string.json`), 'utf8')).string.map((x) => [x.name, x.value]));
    assert.ok(s.get('about_update_store_failed'), l);
    for (const [k, v] of s) if (/^about_update/.test(k)) assert.doesNotMatch(v, /GitHub|镜像|鏡像|mirror|ミラー|espejo/i, `${l} ${k}`);
    for (const k of ['widget_edit_scroll_subtitle', 'widget_scroll_dialog_body']) {
      assert.doesNotMatch(s.get(k), /ROM|厂商|廠商|launcher|manufacturer|メーカー|fabricante/i, `${l} ${k}`);
    }
  }
});

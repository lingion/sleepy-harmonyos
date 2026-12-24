// UpdateChangelogDialog ↔ Android UpdateChangelogDialog.kt 契约 (2026-12-13)。
// Android 真源 github/main @ 2821323d2 (v1.1.0 + d9386b204 致谢修订):
//   只保留 Failed 状态: 标题 titleLarge22/28 Bold, 取消与重试两钮; 鸿蒙经应用市场
//   更新, 没有应用内下载、安装与内置更新日志。
// 红绿: UPDATE_CHANGELOG_PARITY_ROOT 指向 git show HEAD 导出树时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

const repoRoot = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const ROOT = process.env.UPDATE_CHANGELOG_PARITY_ROOT ?? repoRoot;
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const readShared = (p) => fs.readFileSync(p.startsWith('/') ? p : path.join(repoRoot, p), 'utf8');

const dlg = read('entry/src/main/ets/components/UpdateChangelogDialog.ets');

test('UC1 标题 = titleLarge22/28 Bold (kt:95 显式覆盖, 非 headlineSmall/20)', () => {
  assert.match(dlg, /fontSize\(SleepyTypography\.titleLarge\.fontSize\)/);
  assert.match(dlg, /lineHeight\(SleepyTypography\.titleLarge\.lineHeight\)/);
  const title = dlg.slice(dlg.indexOf('// ── 标题 ──'));
  const body = title.slice(0, title.indexOf('// ── 正文 ──'));
  assert.match(body, /fontWeight\(FontWeight\.Bold\)/);
  assert.doesNotMatch(body, /\.fontSize\(20\)/);
});

test('UC2 只有查询失败这一种弹窗, 不再内置更新日志和下载安装分支', () => {
  const phases = [...dlg.match(/export enum UpdateDialogPhase \{[\s\S]*?\n\}/)[0].matchAll(/^  (\w+) =/gm)].map((m) => m[1]);
  assert.deepEqual(phases, ['IDLE', 'CHECKING', 'FAILED']);
  assert.doesNotMatch(dlg, /EMBEDDED_CHANGELOG|parseMarkdown|onDownload|onCancelDownload|Progress\(/);
  assert.doesNotMatch(dlg, /update_downloading|update_installing|update_found_title|update_download/);
  assert.match(dlg, /if \(this\.phase === UpdateDialogPhase\.FAILED\) \{/);
});

test('UC3 取消键 = update_cancel: glass 与 classic 各一处', () => {
  const hits = dlg.match(/app\.string\.update_cancel/g) ?? [];
  assert.equal(hits.length, 2);
  assert.equal((dlg.match(/app\.string\.update_retry/g) ?? []).length, 2);
});

test('UC8 壳双分支: classic 84%+r28+High+M3 scrim / glass max320+r34+透明模糊+scrim0.2|0.48+confirm槽 (kt:84/135)', () => {
  // classic
  assert.match(dlg, /\.width\('84%'\)/);
  assert.match(dlg, /\.borderRadius\(28\)/);
  assert.match(dlg, /surfaceContainerHigh\)/);
  // glass
  assert.match(dlg, /this\.dockTheme === DOCK_THEME_LIQUID_GLASS/);
  assert.match(dlg, /dialogShellMaxWidth\(true\)/);
  assert.match(dlg, /dialogShellRadius\(true\)/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  assert.match(dlg, /padding\(\{ left: 30, right: 30, top: 22, bottom: 4 \}\)/);
  assert.match(dlg, /this\.ActionsBlock\(\);/);
  assert.doesNotMatch(dlg, /\.shadow\(/, 'M3 AlertDialog 无自绘投影');
});

test('UC10 版本真值 = 1.1.0.3 / 10104 (app.json5 + VersionUtils 回落同值)', () => {
  const app = JSON.parse(readShared('AppScope/app.json5').replace(/^\s*\/\/.*$/gm, ''));
  assert.equal(app.app.versionName, '1.1.0.3');
  assert.equal(app.app.versionCode, 10104);
  const vu = read('entry/src/main/ets/utils/VersionUtils.ets');
  const nameHits = vu.match(/return '1\.1\.0\.3';/g) ?? [];
  const codeHits = vu.match(/return 10104;/g) ?? [];
  assert.equal(nameHits.length, 2, 'getVersionName 两处回落');
  assert.equal(codeHits.length, 2, 'getVersionCode 两处回落');
});

test('UC11 六语言 update_cancel 键存在且值取 Android 原文', () => {
  const expect = { base: '取消', zh_CN: '取消', zh_TW: '取消', en_US: 'Cancel', es_ES: 'Cancelar', ja_JP: 'キャンセル' };
  for (const loc of Object.keys(expect)) {
    const d = JSON.parse(readShared(`entry/src/main/resources/${loc}/element/string.json`));
    const m = new Map(d.string.map((x) => [x.name, x.value]));
    assert.equal(m.get('update_cancel'), expect[loc], `${loc} update_cancel`);
  }
});

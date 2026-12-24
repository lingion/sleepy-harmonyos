// UpdateChangelogDialog ↔ Android UpdateChangelogDialog.kt 契约 (2026-12-13)。
// Android 真源 github/main @ 2821323d2 (v1.1.0 + d9386b204 致谢修订):
//   kt:88-95 标题三分支 + titleLarge.copy(Bold)=22/28 Bold (显式覆盖, 非 headlineSmall);
//   kt:92/113 update_downloading 键 (非 cmp_downloading_pct);
//   kt:136-142/183-189 DialogActionButtons(update_download|update_retry / update_cancel);
//   kt:167-178 下载中全宽 tonal 取消钮 Buttons.shape=large16 + secondaryContainer + MinHeight40;
//   kt:246-272 MarkdownChangelog: 标题 titleLarge22/titleMedium16/titleSmall14 Bold margin(10,2),
//     列表 Row padding(start6,v2) 圆点 accent + Spacer8 + 正文 weight1, 段落 padding(v2);
//   EMBEDDED_CHANGELOG = docs/release-notes-v1.1.0.md 原文 (英文在前中文在后, 两个 H1)。
// 红绿: UPDATE_CHANGELOG_PARITY_ROOT 指向 git show HEAD 导出树时红, 工作树绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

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

test('UC2 下载中文案键 = update_downloading (kt:92/113), cmp_downloading_pct 清零', () => {
  assert.doesNotMatch(dlg, /cmp_downloading_pct/);
  const hits = dlg.match(/app\.string\.update_downloading/g) ?? [];
  assert.equal(hits.length, 2, '标题 + 进度副标题两处');
});

test('UC3 取消键 = update_cancel (kt:141/176/188): glass DialogActionButtons×2 + classic Row×2 + 下载中两态×2', () => {
  const hits = dlg.match(/app\.string\.update_cancel/g) ?? [];
  assert.equal(hits.length, 6, 'UpdateAvailable(glass+classic)/Downloading(glass+classic)/Failed(glass+classic) 六处');
});

test('UC4 下载中取消钮双态: classic min40+large16+tonal+h24v8 (kt:174-186) / glass shape=null 胶囊 r20', () => {
  const seg = dlg.slice(dlg.indexOf('UpdateDialogPhase.DOWNLOADING) {', dlg.indexOf('ActionsBlock()')));
  const body = seg.slice(0, seg.indexOf('UpdateDialogPhase.FAILED'));
  // glass 态: shape=null → CircleShape 胶囊 (min40 → r20)
  const glassSeg = body.slice(0, body.indexOf('} else {'));
  assert.match(glassSeg, /constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(glassSeg, /\.borderRadius\(20\)/);
  assert.match(glassSeg, /backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
  // classic 态: Buttons.shape=large16 tonal
  const classicSeg = body.slice(body.indexOf('} else {'));
  assert.match(classicSeg, /constraintSize\(\{ minHeight: 40 \}\)/);
  assert.match(classicSeg, /borderRadius\(SleepyShapes\.large\)/);
  assert.match(classicSeg, /backgroundColor\(colors\(this\.isDark\)\.secondaryContainer\)/);
  assert.match(classicSeg, /fontSize\(SleepyTypography\.labelLarge\.fontSize\)/);
  assert.match(classicSeg, /fontWeight\(FontWeight\.Medium\)/);
  assert.match(classicSeg, /padding\(\{ left: 24, right: 24, top: 8, bottom: 8 \}\)/);
  assert.doesNotMatch(body, /\.borderRadius\(12\)/, '旧 r12 禁止回潮');
});

test('UC5 Markdown 标题三级 = titleLarge22/titleMedium16/titleSmall14 token (kt:246-252)', () => {
  const fn = dlg.slice(dlg.indexOf('private headingFontSize('));
  const body = fn.slice(0, fn.indexOf('\n  }'));
  assert.match(body, /SleepyTypography\.titleLarge\.fontSize/);
  assert.match(body, /SleepyTypography\.titleMedium\.fontSize/);
  assert.match(body, /SleepyTypography\.titleSmall\.fontSize/);
  assert.doesNotMatch(body, /return 20/);
  assert.match(dlg, /private headingLineHeight\(/);
});

test('UC6 列表行 = space8 + 圆点 accent + 正文 layoutWeight1 + padding(start6,v2) (kt:255-266)', () => {
  const seg = dlg.slice(dlg.indexOf('MarkdownBlockKind.BULLET) {'));
  const body = seg.slice(0, seg.indexOf('} else {'));
  assert.match(body, /Row\(\{ space: 8 \}\)/);
  assert.match(body, /\.layoutWeight\(1\)/);
  assert.match(body, /\.padding\(\{ left: 6, top: 2, bottom: 2 \}\)/);
  assert.match(body, /fontColor\(this\.accentColor\(\)\)/);
});

test('UC7 段落 padding(v2) (kt:268-272)', () => {
  const seg = dlg.slice(dlg.indexOf('MarkdownBlockView(block: MarkdownBlock)'));
  const body = seg.slice(0, seg.indexOf('@Builder', 10));
  const paraIdx = body.lastIndexOf('this.InlineText(block.text);');
  const tail = body.slice(paraIdx);
  assert.match(tail, /\.padding\(\{ top: 2, bottom: 2 \}\)/);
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

test('UC9 EMBEDDED_CHANGELOG = v1.1.0 原文逐行一致 (docs/release-notes-v1.1.0.md)', () => {
  assert.match(dlg, /EMBEDDED_CHANGELOG_VERSION: string = '1\.1\.0'/);
  const m = dlg.match(/EMBEDDED_CHANGELOG_LINES: string\[\] = \[([\s\S]*?)\n\];/);
  assert.ok(m, 'lines array must exist');
  // 反解 TS 字符串字面量 (\\ 与 \' 转义)
  const lines = [];
  const re = /'((?:[^'\\]|\\.)*)'/g;
  let hit;
  while ((hit = re.exec(m[1])) !== null) {
    lines.push(hit[1].replace(/\\'/g, "'").replace(/\\\\/g, '\\'));
  }
  // 真源 = Android 主仓 github/main (2821323d2), 含 d9386b204 PE884818 致谢修订;
  // 旧 worktree b356e2349 的 md 已过时, 不再作真值。
  const truth = execFileSync('git',
    ['-C', (process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy'), 'show', 'github/main:docs/release-notes-v1.1.0.md'],
    { encoding: 'utf8' }).replace(/\n+$/, '').split('\n');
  assert.deepEqual(lines, truth, '内嵌更新日志必须与 Android github/main v1.1.0 release notes 逐行一致');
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

test('UC11 六语言 update_cancel/update_downloading 键存在且值取 Android 原文', () => {
  const expect = {
    base: ['取消', '下载中 %1$d%%'],
    zh_CN: ['取消', '下载中 %1$d%%'],
    zh_TW: ['取消', '下載中 %1$d%%'],
    en_US: ['Cancel', 'Downloading %1$d%%'],
    es_ES: ['Cancelar', 'Descargando %1$d%%'],
    ja_JP: ['キャンセル', 'ダウンロード中 %1$d%%']
  };
  for (const loc of Object.keys(expect)) {
    const d = JSON.parse(readShared(`entry/src/main/resources/${loc}/element/string.json`));
    const m = new Map(d.string.map((x) => [x.name, x.value]));
    assert.equal(m.get('update_cancel'), expect[loc][0], `${loc} update_cancel`);
    assert.equal(m.get('update_downloading'), expect[loc][1], `${loc} update_downloading`);
  }
});

// 教务导入报告/错误弹窗 + 排查全量包契约。
// Android 真源: git show github/main JwImportSession.kt (finishOrReport) +
// JwImportDiagnostics.kt (exportDiagnosticDump) + JwImportDialogs.kt (报告弹窗 / 错误弹窗 /
// launchQqGroupJoin) +
// JwCaptureDump.kt + JwDiagnosticSession.kt + ImportSheet.kt:286-307。
// 纯逻辑模块 (JwCaptureDump / DiagDumpProgress / parseNetworkLiveRoot / 脱敏族) 走
// ts.transpileModule 真跑, zip 用 MigrationZip.zipRead 回读逐文件断言; UI 结构断言读源码。
// 红绿: JW_REPORT_DUMP_ROOT 指向 git show HEAD 导出的旧版树时必须红 (模块缺失/弹窗缺失),
// 工作树必须绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.JW_REPORT_DUMP_ROOT ?? harmonyRoot.pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const ANDROID = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const revision = process.env.SLEEPY_ANDROID_REVISION || execFileSync('git', ['-C', ANDROID, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const kt = (p) => execFileSync('git', ['-C', ANDROID, 'show', `${revision}:${p}`], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });

const importSessionKt = kt('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportSession.kt');
const dialogsKt = kt('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportDialogs.kt');
const dumpKt = kt('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwCaptureDump.kt');
const progressKt = kt('app/src/main/java/com/lingion/sleepy/ui/screen/imports/DiagDumpProgress.kt');
const sessionKt = kt('app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwDiagnosticSession.kt');
const sheetKt = kt('app/src/main/java/com/lingion/sleepy/ui/screen/imports/ImportSheet.kt');

function makeLoader(nativeStubs) {
  const cache = new Map();
  function load(absPath) {
    const filename = absPath.endsWith('.ets') ? absPath : `${absPath}.ets`;
    if (cache.has(filename)) return cache.get(filename).exports;
    const module = { exports: {} };
    cache.set(filename, module);
    const compiled = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
    }).outputText;
    const requireLocal = (specifier) => {
      if (Object.prototype.hasOwnProperty.call(nativeStubs, specifier)) return nativeStubs[specifier];
      assert.ok(specifier.startsWith('.'), `Native dependency without stub: ${specifier} (from ${filename})`);
      return load(path.resolve(path.dirname(filename), specifier));
    };
    vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
      requireLocal, module, module.exports);
    return module.exports;
  }
  return (relative) => load(path.resolve(ROOT, relative));
}

const stubs = {
  '@kit.BasicServicesKit': {
    deviceInfo: { sdkApiVersion: 21, osFullName: 'OpenHarmony 6.0', productModel: 'previewer', brand: 'huawei' },
    pasteboard: {}
  },
  '@kit.AbilityKit': {
    bundleManager: {
      getBundleInfoForSelfSync: () => ({ versionName: '1.1.0', versionCode: 10100 }),
      BundleFlag: { GET_BUNDLE_INFO_DEFAULT: 0 }
    }
  }
};

let dump = null;
let fc = null;
let zip = null;
try {
  const load = makeLoader(stubs);
  dump = load('entry/src/main/ets/jw/JwCaptureDump.ets');
  fc = load('entry/src/main/ets/jw/JwWebViewFrameCapture.ets');
  zip = load('entry/src/main/ets/utils/MigrationZip.ets');
} catch (e) {
  dump = null;
}
const requireDump = () => {
  assert.ok(dump !== null, 'JwCaptureDump.ets 缺失或不可加载 (排查全量包未移植)');
  return dump;
};

const page = (() => { try { return read('entry/src/main/ets/pages/imports/JwImportPage.ets'); } catch (e) { return ''; } })();
const sheet = (() => { try { return read('entry/src/main/ets/components/ImportSheet.ets'); } catch (e) { return ''; } })();
const login = (() => { try { return read('entry/src/main/ets/pages/imports/JwWebViewLoginScreen.ets'); } catch (e) { return ''; } })();

const school = {
  sortKey: 'H', name: '测试大学', url: 'https://jw.example.edu.cn/', type: 'qz',
  status: 'supported', aliases: [], sortKeyFull: 'ceshi', catalogId: 'test-1'
};
function makeResult(status, courseCount) {
  const d = requireDump();
  return new fc.FrameCaptureResult(['(top)', 'main'], '<html>课表</html>', ['anchorA'],
    status, courseCount, [], 1, 2, [], 'hint',
    [['(top)', '<html>top</html>'], ['(top)/main', '<html>main</html>']]);
}
const session = {
  sessionId: '20261213-120000', netlog: '# netlog\n', consoleText: '# console\n',
  jsNetworkJson: '[]', downloadsText: '# Download metadata\n'
};

// ─────────────────────────── 纯逻辑真跑 ───────────────────────────

test('RD1 DumpStage 9 段顺序 = kt 枚举序; label 键 6 语言齐全', () => {
  const d = requireDump();
  assert.equal(d.DUMP_STAGE_COUNT, 9);
  const order = ['DomInventory', 'Storage', 'Links', 'NetworkSnapshot', 'NetworkReplay',
    'ResourceReplay', 'Cookies', 'ZipAssembly', 'SaveShare'];
  order.forEach((name, i) => assert.equal(d.DumpStage[name], i, `${name} 序位漂移`));
  assert.match(progressKt, /enum class DumpStage[\s\S]*?DomInventory[\s\S]*?SaveShare/);
  const keys = order.map((name) => d.dumpStageLabelKey(d.DumpStage[name]));
  for (const loc of ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP']) {
    const names = new Set(JSON.parse(fs.readFileSync(path.join(harmonyRoot.pathname,
      `entry/src/main/resources/${loc}/element/string.json`), 'utf8')).string.map((x) => x.name));
    for (const key of keys) assert.ok(names.has(key), `${loc} 缺 ${key}`);
  }
});

test('RD2 DiagDumpProgress percent = floor(stepsDone*100/9) 钳位 0..100', () => {
  const d = requireDump();
  const p4 = new d.DiagDumpProgress(d.DumpStage.NetworkReplay, 4);
  assert.equal(p4.percent, 44);
  assert.equal(p4.totalCount, 9);
  assert.equal(new d.DiagDumpProgress(d.DumpStage.SaveShare, 9).percent, 100);
  assert.equal(new d.DiagDumpProgress(d.DumpStage.DomInventory, 0).percent, 0);
  assert.equal(new d.DiagDumpProgress(d.DumpStage.DomInventory, 99).percent, 100);
  assert.match(progressKt, /\(stepsDone \* 100 \/ totalCount\)\.coerceIn\(0, 100\)/);
});

test('RD3 parseNetworkLiveRoot 三形态归一 (双引号 eval 回传 / 裸数组 / 对象)', () => {
  const d = requireDump();
  assert.deepEqual(d.parseNetworkLiveRoot('[{"a":1}]'), { live: [{ a: 1 }] });
  assert.deepEqual(d.parseNetworkLiveRoot(JSON.stringify('{"live":[{"b":2}]}')), { live: [{ b: 2 }] });
  assert.deepEqual(d.parseNetworkLiveRoot('{"live":[],"replay":[]}'), { live: [], replay: [] });
  assert.deepEqual(d.parseNetworkLiveRoot(null), {});
  assert.deepEqual(d.parseNetworkLiveRoot('not json'), {});
});

test('RD4 脱敏族: Cookie 值 / JSON 凭据键 / URL query 凭据 / form 对', () => {
  const d = requireDump();
  // kt redactCookies (kt:506-514): Cookie 值一律脱敏 (只留名称清单), 不区分键名
  assert.equal(d.redactCookies('SESSIONID=abc; token=xyz; ok=1'),
    'SESSIONID=<redacted>; token=<redacted>; ok=<redacted>');
  assert.equal(d.redactCookies('(no cookies captured)'), '(no cookies captured)');
  const storage = JSON.parse(d.redactJsonSecrets('{"localStorage":{"password":"p","ok":"1"}}'));
  assert.equal(storage.localStorage.password, '<redacted>');
  assert.equal(storage.localStorage.ok, '1');
  const rows = JSON.parse(d.redactJsonSecrets(JSON.stringify([
    { url: 'https://x/a?token=t', requestBody: 'password=p&keep=1', responseHeaders: { 'Set-Cookie': 's' } }
  ])));
  assert.equal(rows[0].url, 'https://x/a?token=<redacted>');
  assert.equal(rows[0].requestBody, 'password=<redacted>&keep=1');
  assert.equal(rows[0].responseHeaders['Set-Cookie'], '<redacted>');
  // kt REDACTED_KEYS 全名单都在鸿蒙名单
  const ktKeys = dumpKt.match(/private val REDACTED_KEYS = setOf\(([\s\S]*?)\)/)[1]
    .match(/"([a-z]+)"/g).map((s) => s.slice(1, -1));
  assert.ok(ktKeys.length >= 20, 'REDACTED_KEYS 提取失败');
  for (const key of ktKeys) {
    const probe = d.redactCookies(`${key}=v`);
    assert.equal(probe, `${key}=<redacted>`, `REDACTED_KEYS 漏 ${key}`);
  }
});

test('RD5 buildZip 真跑: zip 布局 / summary 字段 / 选中帧 0- 前缀 / INDEX 文案', () => {
  const d = requireDump();
  const bytes = d.JwCaptureDump.buildZip(school, makeResult(fc.FrameCaptureStatus.OK, 3), session,
    '{"url":"u","total":1,"items":[]}', 'SESSIONID=abc; token=xyz',
    '{"localStorage":{"password":"p","ok":"1"}}', '{"links":[]}',
    '[{"url":"u","body":"B1"},{"url":"v","error":"e"}]',
    '{"live":[{"url":"https://x/a?token=t","method":"POST","requestBody":"password=p","responseBody":"resp","responseHeaders":{"Set-Cookie":"s"}}],"replay":[{"u":1}],"weeks":[{"w":1}]}');
  const entries = zip.zipRead(bytes);
  const names = entries.map((e) => e.name);
  const get = (n) => zip.utf8Decode(entries.find((e) => e.name === n).data);
  for (const required of ['summary.txt', 'INDEX.txt', 'dom-inventory.txt', 'netlog.txt', 'console.txt',
    'cookies-full.txt', '5-storage/storage.json', '2-inline/links.json', '4-net-replay/manifest.json',
    '4-net-replay/1.body', '4-net-live/manifest.json', '4-net-live/1.body',
    '4-net-replay-withparam/manifest.json', '4-net-replay-weeks/manifest.json',
    '6-logs/network-live.json', '6-logs/all-urls.txt', '6-logs/response-headers.txt',
    '6-logs/capture.har', '6-logs/collection-summary.json', 'env/device.txt', '6-logs/collect-log.txt']) {
    assert.ok(names.includes(required), `zip 缺 ${required}`);
  }
  // 选中帧 0- 前缀, 其余帧编号 (kt writeFrames)
  assert.ok(names.some((n) => n.startsWith('frames/0-')), '选中帧必须 0- 前缀');
  assert.ok(names.some((n) => /^frames\/1-/.test(n)), '非选中帧编号从 1 起');
  assert.ok(!names.includes('4-net-replay/2.body'), 'error 条目只留元数据不落 body');
  const summary = get('summary.txt');
  assert.match(summary, /session=20261213-120000/);
  assert.match(summary, /appVersion=1\.1\.0 \(10100\)/);
  assert.match(summary, /school=测试大学 type=qz url=https:\/\/jw\.example\.edu\.cn\//);
  assert.match(summary, /status=OK/);
  assert.match(summary, /courseCount=3/);
  assert.match(summary, /selectedFramePath=\(top\)\/main/);
  assert.equal(get('cookies-full.txt'), 'SESSIONID=<redacted>; token=<redacted>');
  assert.match(get('INDEX.txt'), /Sleepy JW Diagnostic Package \(sleepy-android\)/);
  assert.match(get('INDEX.txt'), /凭据值已由应用自动脱敏/);
  const har = JSON.parse(get('6-logs/capture.har'));
  assert.equal(har.log.version, '1.2');
  assert.equal(har.log.entries.length, 1);
  assert.equal(har.log.entries[0].response.content.text, 'resp');
});

test('RD6 buildZip 无全帧快照时用 result.html 兜底; 空证据有默认占位', () => {
  const d = requireDump();
  const bare = new fc.FrameCaptureResult(null, '<html>only</html>', [], fc.FrameCaptureStatus.WRONG_PAGE);
  const entries = zip.zipRead(d.JwCaptureDump.buildZip(school, bare, session, null, null, null, null, null, null));
  const names = entries.map((e) => e.name);
  const get = (n) => zip.utf8Decode(entries.find((e) => e.name === n).data);
  assert.ok(names.some((n) => n.startsWith('frames/0-')), '无全帧快照必须落 html 兜底');
  assert.equal(get('cookies-full.txt'), '(no cookies captured)');
  assert.equal(get('dom-inventory.txt'), '{"url":"(no document)","total":0,"items":[]}');
  assert.match(get('summary.txt'), /status=WRONG_PAGE/);
  assert.match(get('summary.txt'), /selectedFramePath=<none>/);
});

test('RD7 zipName = sleepy-jw-dump-{sessionId}.zip (kt ZIP_BASE)', () => {
  const d = requireDump();
  assert.equal(d.JwCaptureDump.zipName('20261213-120000'), 'sleepy-jw-dump-20261213-120000.zip');
  assert.match(dumpKt, /private const val ZIP_BASE = "sleepy-jw-dump"/);
});

// ─────────────────────────── 会话证据文本 ───────────────────────────

test('RD8 exportNetlog/exportConsole 头三行 + 时间序行格式 = kt exportNetlog/exportConsole', () => {
  assert.match(sessionKt, /# Format: \+offsetMs METHOD status mime \[MAIN\|sub\] \[REDIRECT\] url/);
  assert.match(login, /# Format: \+offsetMs METHOD status mime \[MAIN\|sub\] \[REDIRECT\] url/);
  assert.match(login, /# Total: ' \+ String\(rows\.length\) \+ ' requests'/);
  assert.match(login, /# Format: \+offsetMs LEVEL sourceId:line:col  message/);
  assert.match(login, /# Total: ' \+ String\(rows\.length\) \+ ' console messages'/);
  // status<0 → unknown, mime 空 → "-" (kt:190)
  assert.match(login, /row\.status < 0 \? 'unknown' : String\(row\.status\)/);
  assert.match(login, /row\.mime\.length > 0 \? row\.mime : '-'/);
  // 请求头 "  > Name: Value" (kt:192)
  assert.match(login, /lines\.push\(`  > \$\{keys\[k\]\}: \$\{row\.requestHeaders\[keys\[k\]\]\}`\)/);
});

test('RD9 console 级别名 = Android MessageLevel.name; jsNetwork 增量桥 + 512KiB/ring500', () => {
  assert.match(login, /function consoleLevelName\(level: number\): string/);
  for (const name of ['DEBUG', 'ERROR', 'INFO', 'LOG', 'WARNING']) {
    assert.ok(login.includes(`return '${name}'`), `consoleLevelName 缺 ${name}`);
  }
  assert.match(login, /level: consoleLevelName\(message\.getMessageLevel\(\)\)/);
  // Android __sleepyNetworkBridge.onNetworkRecord 兼容钩子 (kt:994/2578-2589)
  assert.match(login, /'__sleepyNetworkBridge', \['onNetworkRecord'\]/);
  assert.match(sessionKt, /fun recordJsNetwork\(json: String\)[\s\S]*?take\(512 \* 1024\)/);
  assert.match(login, /json\.length > 512 \* 1024 \? json\.substring\(0, 512 \* 1024\) : json/);
  assert.match(login, /exportJsNetworkText\(\): string/);
  assert.match(login, /'\[' \+ ordered\.join\(','\) \+ '\]'/);
});

// ─────────────────────────── 页面收口/弹窗结构 ───────────────────────────

test('RD10 finishOrReport: 三条成功路径统一收口; unverified → 报告弹窗, supported → 静默完成', () => {
  assert.match(importSessionKt, /suspend fun finishOrReport\(school: JwSchoolInfo\?\)[\s\S]*?school\.isUnverified[\s\S]*?reportDialogSchool = school/);
  assert.match(page, /private async finishOrReport\(school: JwSchoolInfo \| null\): Promise<void>/);
  const fn = page.match(/private async finishOrReport[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(fn, /touchRecentJwSchool\(school\)/);
  assert.match(fn, /isSchoolUnverified\(school\)/);
  assert.match(fn, /this\.reportDialogSchool = school/);
  assert.match(fn, /await this\.completeImport\(\)/);
  // 三条成功路径都走 finishOrReport, 不再各自 completeImport+back
  const perform = page.match(/private async performImport\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(perform, /await this\.finishOrReport\(school\)/);
  const update = page.match(/private async confirmTableUpdate\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(update, /await this\.finishOrReport\(this\.selectedSchool \?\? this\.parsedSchool\)/);
  const target = page.match(/private finishTargetTableImport\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(target, /this\.finishOrReport\(this\.selectedSchool \?\? this\.parsedSchool\)/);
  // kt:1069/780/757 — 异常文案 jw_parse_failed, 不是 pg_import_failed_hm
  assert.match(perform, /app\.string\.jw_parse_failed/);
  assert.doesNotMatch(perform, /pg_import_failed_hm/);
  assert.match(update, /app\.string\.jw_parse_failed/);
  // kt:1067-1071 — 组合作息不兼容 toast
  assert.match(perform, /usableComboScheduleJson\(this\.configTimeJson, this\.configComboScheduleJson\)/);
  assert.match(perform, /app\.string\.jw_combo_schedule_skipped/);
});

test('RD11 报告弹窗: 标题/hint/三键/展开切换/报告正文 surfaceVariant max220; 完成=收口', () => {
  assert.match(dialogsKt, /reportDialogSchool\?\.let \{ ReportDialog\(it, nativeActions\) \}/);
  assert.match(dialogsKt, /fun JwImportSession\.ReportDialog\(school: JwSchoolInfo/);
  assert.match(page, /if \(this\.reportDialogSchool !== null\) \{/);
  assert.match(page, /app\.string\.jw_import_report_title/);
  assert.match(page, /app\.string\.jw_import_report_hint/);
  assert.match(page, /app\.string\.jw_import_report_done/);
  assert.match(page, /app\.string\.jw_import_report_join_qq/);
  assert.match(page, /app\.string\.jw_import_report_copy/);
  const builder = page.match(/ReportDialogContent\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(builder, /app\.string\.jw_diag_success_expand/);
  assert.match(builder, /app\.string\.collapse/);
  assert.match(builder, /app\.string\.jw_diag_export_btn/);
  assert.match(builder, /this\.dumpProgress === null/);
  assert.match(builder, /constraintSize\(\{ maxHeight: 220 \}\)/);
  assert.match(builder, /this\.colors\(\)\.surfaceVariant/);
  assert.match(builder, /SleepyTypography\.bodySmall\.fontSize/);
  assert.match(builder, /app\.string\.jw_diag_progress_step/);
  // closeReportDialog = 清弹窗 → completeImport → importFinished → back (kt:1365-1369)
  const close = page.match(/private closeReportDialog\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(close, /this\.reportDialogSchool = null/);
  assert.match(close, /this\.completeImport\(\)/);
  assert.match(close, /this\.scheduleLeave\(\)/);
  // 报告正文 = JwImportReport.build(school, parsedCourses.length, versionName, versionCode, date)
  assert.match(page, /JwImportReport\.build\(school, this\.parsedCourses\.length,/);
  assert.match(page, /getVersionName\(\), getVersionCode\(\), fullDate\(new Date\(\)\)/);
});

test('RD12 QQ 回路: launchQq 不复制群号; 复制报告只写剪贴板; 降级链 mqqapi→web', () => {
  assert.match(dialogsKt, /fun JwImportSession\.launchQqGroupJoin\(group: String\)/);
  const launch = page.match(/private async launchQqGroupJoin[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(launch.length > 0);
  assert.doesNotMatch(launch, /pasteboard/, 'launchQq 覆盖剪贴板 = 回路断裂');
  assert.match(launch, /mqqapi:\/\/card\/show_pslcard\?src_type=internal&version=1&card_type=group&uin=/);
  assert.match(launch, /mqqapi:\/\/card\/show_pslg\?src_type=internal&version=1&groupuin=/);
  assert.match(launch, /https:\/\/qm\.qq\.com\/cgi-bin\/qm\/qr\?from=app&jump_from=webapi&href=/);
  assert.match(launch, /app\.string\.jw_import_report_qq_manual/);
  const copy = page.match(/private copyReportText\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(copy, /pasteboard\.createPlainTextData\(this\.reportText\(school\)\)/);
  assert.doesNotMatch(copy, /startAbility/);
});

test('RD13 错误弹窗: 双键(确定只关弹窗/导出) + 同弹窗进度卡; 红条已移除', () => {
  assert.match(dialogsKt, /errorMsg\?\.let \{ ErrorDialog\(it, nativeActions\) \}/);
  assert.match(dialogsKt, /fun JwImportSession\.ErrorDialog\(msg: String/);
  assert.match(page, /if \(this\.errorMsg\) \{/);
  assert.doesNotMatch(page, /position\(\{ bottom: 80/, '旧红条残留');
  assert.match(page, /app\.string\.jw_error_dialog_title/);
  const builder = page.match(/ErrorDialogContent\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(builder, /constraintSize\(\{ maxHeight: this\.scrollMax\(320, 240\) \}\)/);
  assert.match(page, /this\.hostHeight = Number\(newArea\.height\)/);
  assert.match(builder, /this\.colors\(\)\.surfaceContainerHigh/);
  assert.match(builder, /app\.string\.jw_diag_progress_step/);
  assert.match(builder, /dumpStageLabelKey\(this\.dumpProgress!\.stage\)/);
  assert.match(builder, /app\.string\.jw_diag_progress_percent/);
  assert.match(builder, /SleepyTypography\.labelLarge\.fontSize/);
  assert.match(builder, /SleepyTypography\.titleSmall\.fontSize/);
  assert.match(builder, /SleepyTypography\.labelMedium\.fontSize/);
  assert.match(builder, /this\.colors\(\)\.surfaceContainer\b/);
  // 确定只关弹窗 (kt #27), 导出走 exportDiagnosticDump; 仅排错时用排错学校
  const at = page.indexOf('if (this.errorMsg) {');
  const block = page.slice(at, page.indexOf('// ── 状态提示条', at));
  assert.match(block, /onConfirm: \(\): void => \{ this\.dismissError\(\); \}/);
  assert.match(block, /this\.exportDiagnosticDump\(this\.diagnosticSchool \?\? this\.parsedSchool \?\? this\.selectedSchool\)/);
  assert.doesNotMatch(block, /router\.back/);
});

test('RD14 dump 管线: 防重入/无记录报错/宣布-再执行/九段顺序/30s+16s 超时/快照单段', () => {
  const fn = page.match(/private exportDiagnosticDump\(school: JwSchoolInfo \| null\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(fn, /if \(this\.dumpProgress !== null\) \{ return; \}/);
  assert.match(fn, /jw_diag_export_failed'\)\.id,\s*getContext\(this\)\.resourceManager\.getStringSync\(\$r\('app\.string\.jw_dump_no_record'\)\)/);
  const run = page.match(/private async runDiagnosticDump[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(run.length > 0);
  // 快照单段分支先行 — live 段序只在 live 管线内断言
  const liveRun = run.slice(run.indexOf('// live 管线'));
  const stages = ['DomInventory', 'Storage', 'Links', 'NetworkSnapshot', 'NetworkReplay',
    'ResourceReplay', 'Cookies', 'ZipAssembly'];
  let last = -1;
  for (const stage of stages) {
    const at = liveRun.indexOf(`this.enterDumpStage(DumpStage.${stage})`);
    assert.ok(at > last, `live 管线段序漂移: ${stage}`);
    last = at;
  }
  assert.match(liveRun, /DIAGNOSTIC_NETWORK_EXPORT_JS, 30000/);
  assert.match(liveRun, /RESOURCE_REPLAY_JS, 16000/);
  assert.match(liveRun, /networkReplayJson !== null \? networkReplayJson : networkLiveSnapshot/);
  // 快照路径单段 ZipAssembly (kt:387-417)
  const snapshotBranch = run.slice(0, run.indexOf('// live 管线'));
  assert.match(snapshotBranch, /enterDumpStage\(DumpStage\.ZipAssembly\)/);
  assert.doesNotMatch(snapshotBranch, /DumpStage\.DomInventory/);
  // 宣布-再执行: entering 先置进度再跑 (kt:381-386)
  const enter = page.match(/private enterDumpStage\(stage: DumpStage\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(enter, /new DiagDumpProgress\(stage, this\.dumpStepsDone\)/);
  // 落盘+分享: picker.save + fileIo + systemShare ZIP_ARCHIVE; 成功 jw_diag_export_saved
  const save = page.match(/private async saveAndShareDump[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(save, /DocumentViewPicker/);
  assert.match(save, /uniformTypeDescriptor\.UniformDataType\.ZIP_ARCHIVE/);
  assert.match(save, /app\.string\.jw_diag_export_saved/);
  assert.match(save, /this\.dumpProgress = null/);
});

test('RD15 抓取回调登记: captureResult(top)/EMPTY_SEMESTER 改判/课程数回填/生命周期五回调', () => {
  assert.match(page, /new FrameCaptureResult\(\['\(top\)'\], html, \[\], FrameCaptureStatus\.OK\)/);
  assert.match(page, /const snapshot: JwDiagnosticSnapshot = await this\.captureSuccessfulDiagnosticSnapshot\(captureResult\);\s*if \(this\.captureIsStale\(generation\)\) \{ return; \}\s*this\.lastDiagnosticSnapshot = snapshot;/);
  assert.match(page, /FrameCaptureStatus\.EMPTY_SEMESTER\)/);
  assert.match(page, /FrameCaptureStatus\.OK, courses\.length\)/);
  // 五回调 (kt:1255-1282)
  assert.match(page, /onCaptureFailed: \(message: string, summary: JwCaptureDiagnosticSummary \| null\): void =>/);
  assert.match(page, /registerDiagnosticCollector: \(collector: JwDiagnosticCollector\): void =>/);
  assert.match(page, /onDiagnosticResult: \(result: FrameCaptureResult\): void =>/);
  assert.match(page, /onWebViewReady: \(\): void =>/);
  assert.match(page, /onWebViewDisposed: \(\): void =>/);
  const failed = page.match(/onCaptureFailed: [\s\S]*?\n            \},/)?.[0] ?? '';
  assert.match(failed, /this\.lastDiagnosticSnapshot = null/);
  // 成功快照四段 JS + cookies (kt:551-608)
  const snap = page.match(/private async captureSuccessfulDiagnosticSnapshot[\s\S]*?\n  \}/)?.[0] ?? '';
  for (const js of ['DOM_INVENTORY_JS', 'STORAGE_JS', 'LINKS_JS', 'DIAGNOSTIC_NETWORK_SNAPSHOT_JS']) {
    assert.ok(snap.includes(js), `成功快照缺 ${js}`);
  }
  assert.match(snap, /currentCookies\(\)/);
});

test('RD16 ImportSheet 顶层错误弹窗: 状态驱动双分支壳单键; promptAction.showDialog 已移除; 导出钮 isApplying', () => {
  assert.match(sheetKt, /if \(errorMsg != null\) \{[\s\S]*?jw_error_dialog_title[\s\S]*?jw_err_dismiss/);
  assert.doesNotMatch(sheet, /promptAction\.showDialog/);
  assert.match(sheet, /if \(this\.errorMsg !== ''\) \{ this\.ErrorDialog\(\); \}/);
  const dlg = sheet.match(/ErrorDialog\(\) \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.ok(dlg.length > 0);
  assert.match(dlg, /dialogShellMaxWidth\(true\)/);
  assert.match(dlg, /dialogShellScrim\(this\.glass\(\), this\.isDark\)/);
  assert.match(dlg, /constraintSize\(\{ maxHeight: this\.scrollMax\(320, 200\) \}\)/);
  assert.match(dlg, /ImportGlassAction\(\{/);
  assert.match(dlg, /this\.str\('jw_err_dismiss'\)/);
  // kt:1641 — 导出钮 enabled = !isApplying
  assert.match(sheet, /@Prop isApplying: boolean = false;/);
  assert.match(sheet, /\.enabled\(!this\.loading && !this\.isApplying && !this\.diagnosticsExporting\)/);
  assert.match(page, /isApplying: this\.isApplying,/);
  assert.match(page, /onExportDiagnostics: \(\): void => \{\s*this\.exportFromConfirmPage\(this\.parsedSchool \?\? this\.selectedSchool\);/);
});

test('RD17 statusMsg Snackbar 语义: Watch 定时自动清, 不永久占据底部 (kt:1559-1565)', () => {
  assert.match(page, /@State @Watch\('onStatusMsgChanged'\) statusMsg: string = "";/);
  const fn = page.match(/private onStatusMsgChanged\(\): void \{[\s\S]*?\n  \}/)?.[0] ?? '';
  assert.match(fn, /setTimeout/);
  assert.match(fn, /this\.statusMsg = ''/);
  assert.match(page, /clearTimeout\(this\.statusTimer\)/);
});

test('RD18 jw_combo_schedule_skipped 6 语言与 Android 逐字一致', () => {
  const map = { base: 'values', zh_CN: 'values-zh-rCN', zh_TW: 'values-zh-rTW', en_US: 'values-en', es_ES: 'values-es', ja_JP: 'values-ja' };
  for (const [loc, dir] of Object.entries(map)) {
    const xml = execFileSync('git', ['-C', ANDROID, 'show', `${revision}:app/src/main/res/${dir}/strings.xml`], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
    const m = xml.match(/<string name="jw_combo_schedule_skipped">([\s\S]*?)<\/string>/);
    assert.ok(m, `Android ${dir} 缺 jw_combo_schedule_skipped`);
    const androidValue = m[1].replace(/\\'/g, "'").replace(/\\"/g, '"').replace(/\\n/g, '\n').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').trim();
    const items = JSON.parse(fs.readFileSync(path.join(harmonyRoot.pathname,
      `entry/src/main/resources/${loc}/element/string.json`), 'utf8')).string;
    const item = items.find((x) => x.name === 'jw_combo_schedule_skipped');
    assert.ok(item, `${loc} 缺 jw_combo_schedule_skipped`);
    assert.equal(item.value, androidValue, `${loc} 文案漂移`);
  }
});

test('RD17 导入失败只在顶层错误弹窗展示一次, 确认表单内只放校验错误', () => {
  const form = sheet.slice(sheet.indexOf('  ConfirmTextContent() {'));
  const block = form.slice(0, form.indexOf('\n  }\n'));
  assert.ok(block.includes('this.confirmError'));
  assert.doesNotMatch(block, /this\.errorMsg/);
});

// 教务排错入口：把页面里的方法取出来真正执行，用假的网页和系统组件代替设备。
// 不访问任何学校网站，也不能代替真机验证。
// 运行：node --test tools/harmony/jw-diagnostic-entry.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const root = new URL('../../', import.meta.url).pathname;
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = path.join(root, 'entry/src/main/ets');
const read = (file) => fs.readFileSync(path.join(ETS, file), 'utf8');
const compile = (code) => ts.transpileModule(code, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
}).outputText;

const cache = new Map();
function load(relative) {
  // 系统组件在电脑上不存在，这里只给空壳。
  if (relative.startsWith('@')) return new Proxy({}, { get: () => ({}) });
  const filename = path.resolve(ETS, relative);
  const file = filename.endsWith('.ets') ? filename : `${filename}.ets`;
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  vm.runInThisContext(`(function(require,module,exports){${compile(fs.readFileSync(file, 'utf8'))}\n})`, { filename: file })(
    (name) => load(name.startsWith('@') ? name : path.resolve(path.dirname(file), name)), module, module.exports);
  return module.exports;
}

const page = read('pages/imports/JwImportPage.ets');
const web = read('pages/imports/JwWebViewLoginScreen.ets');
const select = read('pages/imports/SchoolSelectScreen.ets');
const sheet = read('components/ImportSheet.ets');

/** 取出组件里的一个成员，从声明行到缩进两格的右花括号。 */
function member(source, name) {
  const lines = source.split('\n');
  const from = lines.findIndex((line) =>
    new RegExp(`^  (?:private |static |async )*${name}(?:\\(| = \\()`).test(line));
  assert.ok(from >= 0, `缺少方法 ${name}`);
  if (/\{.*\}\s*;?$/.test(lines[from])) return lines[from];
  const to = lines.findIndex((line, index) => index >= from && /^  \};?$/.test(line));
  return lines.slice(from, to + 1).join('\n');
}

const { createJwSchoolInfo, schoolCanImport, isSchoolUnverified } = load('jw/JwSchoolInfo');
const { JwWiseduParser } = load('jw/JwWiseduParser');
const { FrameCaptureResult, FrameCaptureStatus } = load('jw/JwWebViewFrameCapture');
const { DumpStage, DiagDumpProgress, JwDiagnosticSnapshot } = load('jw/JwCaptureDump');
const { JwSourcePeriods } = load('jw/JwSourcePeriods');
const { JwSgSourceMetadata } = load('jw/JwSgSourceMetadata');
const { JwProtocol } = load('jw/JwProtocol');

const wisedu = JSON.stringify({ code: '0', datas: { xskcb: { rows: [
  { KCM: '课程一', SKJS: '教师甲', SKZC: '1111', SKXQ: '2', KSJC: '3', JSJC: '4', JASMC: '逸01', JXBID: 'A1' },
  { KCM: '课程二', SKJS: '', SKZC: '1010', SKXQ: '7', KSJC: '1', JSJC: '1', JASMC: '', JXBID: 'A2' }
] } } });
const supported = createJwSchoolInfo('A', '甲校', 'https://jw.example/', 'wisedu', 'supported');
const unverified = createJwSchoolInfo('B', '乙校', 'https://jw2.example/', 'wisedu', 'unverified');
const pending = createJwSchoolInfo('C', '丙校', '', 'wisedu', 'pending');
const Stage = { SelectSchool: 0, WebViewLogin: 1, ConfigureConfirm: 2 };
const deferred = () => { let resolve; const promise = new Promise((r) => { resolve = r; }); return { promise, resolve }; };

const PAGE_METHODS = ['onSchoolSelected', 'onDiagnoseSchool', 'openDiagnosticLogin', 'confirmCatalogNotice', 'leaveWebView', 'onHtmlCaptured',
  'captureAndParse', 'captureIsStale', 'captureSuccessfulDiagnosticSnapshot', 'dumpEvalJs', 'dumpReplayJs', 'enterDumpStage',
  'leaveDumpStage', 'reportDumpOutcome', 'cancelDump', 'exportDiagnosticDump', 'exportFromConfirmPage', 'runDiagnosticDump',
  'saveAndShareDump', 'dumpSessionTexts', 'webViewDisposed', 'confirmImport', 'requestShsmuStartDate', 'replyShsmuStart'];

/** 用页面真实方法拼一个可执行对象；网页、选择器、分享面板都是假的。 */
function makePage(overrides = {}) {
  const log = { picker: 0, share: 0, writes: 0, opened: 0 };
  const $r = (name) => ({ id: name.replace(/^app\.\w+\./, '') });
  const text = (id, ...args) => [typeof id === 'string' ? id : id.id, ...args].join('|');
  const context = { resourceManager: { getStringSync: text } };
  const scope = {
    $r, getContext: () => context, Stage, console: { log() {}, info() {}, warn() {}, error() {} },
    schoolCanImport, isSchoolUnverified, JwProtocol, FrameCaptureResult, FrameCaptureStatus, JwDiagnosticSnapshot,
    DumpStage, DiagDumpProgress, JwSourcePeriods, JwSgSourceMetadata,
    JwDiagnosticCapture: fs.existsSync(path.join(ETS, 'jw/JwDiagnosticCapture.ets'))
      ? load('jw/JwDiagnosticCapture').JwDiagnosticCapture : undefined,
    JwShsmuCaptureCalendar: { isDatedCapture: () => false, date: () => null }, UcasDetailFetch: { enrich: async (h) => h },
    JwImportPage: { readThuSkipped: () => 0 },
    JwSourceTableName: { resolve: () => '课表' },
    JwSourceCalendar: { resolveStartDate: () => '2026-09-07', resolveWeekCount: () => 20 },
    inferSmartPeriodConfig: () => ({}), SmartPeriodConfig: class {}, TimeSlotRow: class {},
    DOM_INVENTORY_JS: 'dom', STORAGE_JS: 'storage', LINKS_JS: 'links', DIAGNOSTIC_NETWORK_SNAPSHOT_JS: 'net',
    DIAGNOSTIC_NETWORK_EXPORT_JS: 'export', RESOURCE_REPLAY_JS: 'replay',
    JwCaptureDump: { buildZip: () => new Uint8Array([1, 2]), zipName: () => 'dump.zip' },
    picker: { DocumentViewPicker: class { async save() { log.picker++; return scope.pick ? await scope.pick() : ['file://dump.zip']; } } },
    fileIo: { OpenMode: { READ_WRITE: 1, CREATE: 2, TRUNC: 4 }, openSync: () => ({ fd: 1 }), writeSync: () => { log.writes++; }, closeSync() {} },
    uniformTypeDescriptor: { UniformDataType: { ZIP_ARCHIVE: 'zip' } },
    systemShare: { SelectionMode: {}, SharePreviewMode: {}, SharedData: class {}, ShareController: class { async show() { log.share++; } } },
    pick: null
  };
  const names = Object.keys(scope);
  const body = compile(`class Harness {\n${PAGE_METHODS.map((name) => member(page, name)).join('\n')}\n}\nmodule.exports = Harness;`);
  const module = { exports: {} };
  // scope.pick 需要随时可换，所以选择器从 scope 对象读取。
  vm.runInThisContext(`(function(module,exports,${names.join(',')}){${body}\n})`)(module, module.exports, ...names.map((n) => scope[n]));
  const self = new module.exports();
  Object.assign(self, {
    jwViewModel: {
      supportsProtocol: (type) => type === 'wisedu', detectProtocol: () => null, lastAttempts: [], lastDiagAttempts: [],
      parseHtml: (html) => new JwWiseduParser(html).generateCourseList(), toCourseEntities: () => []
    },
    stage: Stage.SelectSchool, errorMsg: '', statusMsg: '', leaving: false, isApplying: false,
    catalogNoticeSchool: null, catalogNoticeForDiagnostics: false, selectedSchool: null, diagnosticSchool: null,
    diagnosticCapture: null, activeImport: false, incomingDraftId: '', selectedSgAdapterId: '', importSourceJson: '原来源',
    parsedCourses: [], parsedSchool: null, configTableName: '', configStartDate: '', configRows: [], thuSkippedCount: 0,
    dumpProgress: null, dumpStepsDone: 0, dumpOutcome: '', dumpGeneration: 0, dumpNeedsWebView: false, captureGeneration: 0,
    confirmDiagnosticsExpanded: false, lastCaptureResult: null, lastDiagnosticSnapshot: null, lastSessionId: 's',
    shsmuStartReply: null, shsmuStartDialog: false, targetTableId: 0, updateTable: false, db: null, repo: null,
    webViewAlive: true, configTermWeekText: '20', confirmError: '',
    diagnosticCollector: {
      evaluateJsForDiagnostics: async () => '{}', evaluateReplayJs: async () => '{}', currentCookies: async () => 'a=b',
      diagnosticSessionId: () => 's', exportNetlogText: () => '', exportConsoleText: () => '',
      exportJsNetworkText: () => '[]', exportDownloadsText: () => ''
    },
    openCourseSelection() { log.opened++; }, diagnoseEmptyCapture: () => '空学期'
  }, overrides);
  return { self, log, scope };
}
const settle = () => new Promise((resolve) => setTimeout(resolve, 5));

// ─── 选校列表 ───────────────────────────────────────────────

test('学校行有独立的排错按钮，不可导入的学校没有', () => {
  const button = member(select, 'DiagnoseButtonBuilder');
  assert.match(button, /jw_diag_school_action/);
  assert.match(button, /\.width\(44\)\s*\.height\(44\)/);
  assert.match(button, /\.accessibilityText\(/);
  const row = member(select, 'SchoolRowBuilder');
  assert.match(row, /if \(schoolCanImport\(school, JwParserRegistry\.supports\(school\.type\)\)\) \{\s*this\.DiagnoseButtonBuilder\(school\.name, \(\) => \{ this\.onDiagnoseSchool\(school\); \}\)/);
  assert.match(row, /\.onClick\(\(\) => onClick\(\)\)/, '点整行仍是导入');
  assert.match(member(select, 'UrlDirectRowBuilder'), /if \(this\.urlRowCanDiagnose\(\)\) \{\s*this\.DiagnoseButtonBuilder\(/);
  // 最近、附近、搜索结果和多个网址候选都用同一个学校行。
  assert.ok(select.match(/this\.SchoolRowBuilder\(/g).length >= 4);
});

test('网址直达行只在能导入时提供排错，并且不走导入回调', () => {
  const Harness = (() => {
    const module = { exports: {} };
    const methods = ['urlRowCanDiagnose', 'onUrlRowDiagnose', 'onUrlRowClick'].map((n) => member(select, n)).join('\n');
    vm.runInThisContext(`(function(module,schoolCanImport,JwParserRegistry){${compile(`class H {${methods}}\nmodule.exports = H;`)}\n})`)(
      module, schoolCanImport, { supports: () => true });
    return module.exports;
  })();
  const run = (selections) => {
    const calls = [];
    const self = new Harness();
    self.urlSelections = () => selections;
    self.onDiagnoseSchool = (s) => calls.push(`排错 ${s.name}`);
    self.onSchoolSelected = (s) => calls.push(`导入 ${s.name}`);
    const shown = self.urlRowCanDiagnose();
    self.onUrlRowDiagnose();
    self.onUrlRowClick();
    return { shown, calls };
  };
  assert.deepEqual(run([supported]), { shown: true, calls: ['排错 甲校', '导入 甲校'] });
  assert.equal(run([pending]).shown, false);
});

test('排错入口不改所选学校；未验证学校先提示', () => {
  const { self } = makePage();
  self.onDiagnoseSchool(supported);
  assert.equal(self.stage, Stage.WebViewLogin);
  assert.equal(self.diagnosticSchool, supported);
  assert.equal(self.selectedSchool, null);
  assert.equal(self.importSourceJson, '原来源');

  const second = makePage().self;
  second.onDiagnoseSchool(unverified);
  assert.equal(second.stage, Stage.SelectSchool);
  assert.equal(second.catalogNoticeSchool, unverified);
  second.confirmCatalogNotice();
  assert.equal(second.stage, Stage.WebViewLogin);
  assert.equal(second.diagnosticSchool, unverified);
  assert.equal(second.selectedSchool, null);
});

test('先看过排错提示再正常选校，仍然走导入', () => {
  const { self } = makePage();
  self.onDiagnoseSchool(unverified);
  self.catalogNoticeSchool = null;
  self.onSchoolSelected(unverified);
  self.confirmCatalogNotice();
  assert.equal(self.selectedSchool, unverified);
  assert.equal(self.diagnosticSchool, null);

  const blocked = makePage().self;
  blocked.onDiagnoseSchool(pending);
  blocked.confirmCatalogNotice();
  assert.equal(blocked.stage, Stage.SelectSchool);
  assert.equal(blocked.diagnosticSchool, null);
});

// ─── 仅排错抓取 ───────────────────────────────────────────────

const periods = [{ node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:50', end: '09:35' }];

test('排错抓取只展示结果，不写待导入状态', async () => {
  const { self, log } = makePage();
  self.onDiagnoseSchool(supported);
  await self.onHtmlCaptured(wisedu, supported, periods, '');
  assert.equal(self.diagnosticCapture.courses.length, 2);
  assert.equal(self.diagnosticCapture.periodCount, 2);
  assert.equal(self.diagnosticCapture.school, supported);
  assert.equal(self.stage, Stage.WebViewLogin, '停在教务页面');
  assert.deepEqual([self.parsedCourses.length, self.parsedSchool, self.selectedSchool, self.configTableName,
    self.importSourceJson, self.activeImport, log.opened, self.statusMsg], [0, null, null, '', '原来源', false, 0, '']);
});

test('正常导入照旧进入勾选', async () => {
  const { self, log } = makePage();
  self.onSchoolSelected(supported);
  await self.onHtmlCaptured(wisedu, supported, periods, '');
  assert.equal(self.diagnosticCapture, null);
  assert.equal(self.parsedCourses.length, 2);
  assert.equal(self.stage, Stage.ConfigureConfirm);
  assert.equal(log.opened, 1);
  // 抓到课程即进入可保留草稿的状态。
  assert.equal(self.activeImport, true);
});

for (const diagnose of [true, false]) {
  test(`${diagnose ? '排错' : '导入'}时返回列表，迟到的抓取结果不再弹出`, async () => {
    const wait = deferred();
    const { self, log } = makePage();
    self.diagnosticCollector.evaluateJsForDiagnostics = () => wait.promise;
    if (diagnose) self.onDiagnoseSchool(supported); else self.onSchoolSelected(supported);
    const running = self.onHtmlCaptured(wisedu, supported, periods, '');
    self.leaveWebView();
    wait.resolve('{}');
    await running;
    assert.equal(self.stage, Stage.SelectSchool);
    assert.equal(self.diagnosticCapture, null);
    assert.equal(self.diagnosticSchool, null);
    assert.deepEqual([self.parsedCourses.length, self.errorMsg, self.statusMsg, log.opened], [0, '', '', 0]);
    // 已经回到列表后才送到的网页内容同样忽略。
    await self.onHtmlCaptured(wisedu, supported, periods, '');
    assert.deepEqual([self.stage, self.parsedCourses.length, self.diagnosticCapture], [Stage.SelectSchool, 0, null]);
  });
}

test('离开后解析才报错也不弹错误框', async () => {
  const wait = deferred();
  const { self } = makePage();
  self.diagnosticCollector.evaluateJsForDiagnostics = () => wait.promise.then(() => { throw new Error('网页已关闭'); });
  self.onDiagnoseSchool(supported);
  const running = self.onHtmlCaptured(wisedu, supported, periods, '');
  self.leaveWebView();
  wait.resolve();
  await running;
  assert.equal(self.errorMsg, '');
});

// ─── 导出 ───────────────────────────────────────────────

test('离开网页时取消现场导出，之后不再保存或分享', async () => {
  const wait = deferred();
  const { self, log } = makePage({ stage: Stage.WebViewLogin });
  self.lastCaptureResult = new FrameCaptureResult(['(top)'], '<html/>', [], FrameCaptureStatus.WRONG_PAGE);
  self.diagnosticCollector.evaluateReplayJs = () => wait.promise;
  self.exportDiagnosticDump(supported);
  await settle();
  assert.notEqual(self.dumpProgress, null);
  self.leaveWebView();
  assert.equal(self.dumpProgress, null);
  wait.resolve('{}');
  await settle();
  assert.deepEqual([log.picker, log.share, self.statusMsg, self.dumpOutcome, self.dumpProgress], [0, 0, '', '', null]);
});

test('抓取成功后网页销毁时，立即取消仍要读取网页的导出', async () => {
  const wait = deferred();
  const { self, log, scope } = makePage({ stage: Stage.WebViewLogin });
  self.lastCaptureResult = new FrameCaptureResult(['(top)'], '<html/>', [], FrameCaptureStatus.WRONG_PAGE);
  self.diagnosticCollector.evaluateReplayJs = () => wait.promise;
  self.exportDiagnosticDump(supported);
  await settle();
  assert.equal(self.dumpProgress.stage, DumpStage.NetworkReplay);
  self.stage = Stage.ConfigureConfirm;
  self.webViewDisposed();
  assert.equal(self.webViewAlive, false);
  assert.equal(self.dumpProgress, null, '确认导入和导出按钮立即可用');
  // 随后用快照新开的导出不受旧导出影响。
  const picking = deferred();
  self.lastDiagnosticSnapshot = new JwDiagnosticSnapshot(new FrameCaptureResult(['(top)'], '', [], FrameCaptureStatus.OK));
  scope.pick = () => picking.promise;
  self.exportFromConfirmPage(supported);
  await settle();
  wait.resolve(null);
  await settle();
  assert.equal(log.picker, 1, '只有新导出打开保存窗口');
  assert.equal(self.dumpProgress.stage, DumpStage.SaveShare);
  picking.resolve([]);
  await settle();
  assert.equal(self.dumpProgress, null);
});

for (const live of [true, false]) {
  test(`${live ? '网页内容已经读完' : '用快照打包'}的导出，不因网页销毁而取消`, async () => {
    const picking = deferred();
    const { self, log, scope } = makePage({ stage: Stage.WebViewLogin });
    const result = new FrameCaptureResult(['(top)'], '', [], FrameCaptureStatus.OK);
    self.lastCaptureResult = result;
    if (!live) self.lastDiagnosticSnapshot = new JwDiagnosticSnapshot(result);
    scope.pick = () => picking.promise;
    self.exportDiagnosticDump(supported);
    await settle();
    assert.equal(self.dumpProgress.stage, DumpStage.SaveShare);
    self.webViewDisposed();
    assert.notEqual(self.dumpProgress, null);
    picking.resolve(['file://dump.zip']);
    await settle();
    assert.deepEqual([log.picker, log.writes, self.dumpProgress], [1, 1, null]);
    assert.equal(self.dumpOutcome, 'jw_diag_export_saved|dump.zip');
  });
}

test('网页组件的销毁回调接到取消导出的处理', () => {
  assert.match(page, /onWebViewDisposed: \(\): void => \{\s*this\.webViewDisposed\(\);\s*\}/);
});

test('打包期间不能确认导入，开始导入后不能导出', async () => {
  const { self, log } = makePage({ stage: Stage.ConfigureConfirm });
  self.dumpProgress = new DiagDumpProgress(DumpStage.ZipAssembly, 0);
  self.configTermWeekText = '不是数字';
  self.confirmImport();
  assert.equal(self.confirmError, '', '打包时点确认没有反应');
  self.dumpProgress = null;
  self.confirmImport();
  assert.notEqual(self.confirmError, '');

  self.lastDiagnosticSnapshot = new JwDiagnosticSnapshot(new FrameCaptureResult(['(top)'], '', [], FrameCaptureStatus.OK));
  self.isApplying = true;
  self.exportFromConfirmPage(supported);
  await settle();
  assert.equal(log.picker, 0);
  self.isApplying = false;
  self.exportFromConfirmPage(supported);
  await settle();
  assert.equal(log.picker, 1);
  assert.equal(self.dumpOutcome, 'jw_diag_export_saved|dump.zip', '结果留在本区域');
  assert.equal(self.stage, Stage.ConfigureConfirm, '导出不等于导入');
  assert.equal(log.opened, 0);
});

test('没有抓取记录时，原因同样显示在本区域', () => {
  const { self } = makePage({ stage: Stage.ConfigureConfirm });
  self.exportFromConfirmPage(supported);
  assert.match(self.dumpOutcome, /jw_diag_export_failed/);
});

test('网页组件销毁后忽略迟到的脚本回调', () => {
  const module = { exports: {} };
  const toasts = [];
  vm.runInThisContext(`(function(module,JwProtocol,promptAction,getContext,$r){${compile(
    `class H {${member(web, 'handleWiseduResult')}\n${member(web, 'completeBudget')}}\nmodule.exports = H;`)}\n})`)(
    module, JwProtocol, { showToast: (t) => toasts.push(t) }, () => ({ resourceManager: { getStringSync: () => '' } }), () => ({ id: 0 }));
  const self = new module.exports();
  const delivered = [];
  Object.assign(self, { disposed: true, budgetCaptureId: null, sgInteraction: null, school: supported,
    cancelCapture() {}, isSg: () => false, onHtmlCaptured: (html) => { delivered.push(html); return Promise.resolve(); } });
  self.handleWiseduResult(JSON.stringify({ ok: true, data: 'x' }));
  self.handleWiseduResult(JSON.stringify({ ok: false, err: '超时' }));
  assert.deepEqual([delivered, toasts], [[], []]);
  assert.match(member(web, 'aboutToDisappear'), /this\.disposed = true;/);
});

test('排错模式的抓取条说明不会保存课表', () => {
  assert.match(web, /@Prop diagnosticOnly: boolean = false;/);
  assert.match(web, /this\.diagnosticOnly \? \$r\('app\.string\.jw_diag_capture_hint'\) : \$r\('app\.string\.jw_after_login'\)/);
  assert.equal(web.match(/this\.diagnosticOnly \? \$r\('app\.string\.jw_diag_capture'\) : \$r\('app\.string\.jw_import_page'\)/g)?.length, 2);
  assert.match(page, /diagnosticOnly: this\.diagnosticSchool !== null,/);
});

// ─── 结果文字与界面接线 ───────────────────────────────────────

test('结果逐条列出课程名、星期、节次、周次、教师和教室', () => {
  const { JwDiagnosticCapture, diagnosticCourseRows } = load('jw/JwDiagnosticCapture');
  const courses = new JwWiseduParser(wisedu).generateCourseList();
  const capture = new JwDiagnosticCapture(supported, courses, 2);
  const days = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  const rows = diagnosticCourseRows(capture.courses, days, '单周', '双周', '未提供');
  assert.deepEqual(rows.map((r) => [r.name, r.day, r.startNode, r.endNode, r.weeks, r.teacher, r.room]), [
    ['课程一', '周二', 3, 4, '1-4', '教师甲', '逸01'],
    ['课程二', '周日', 1, 1, '1-3 单周', '未提供', '未提供']
  ]);
  const strange = diagnosticCourseRows([{ ...courses[0], day: 9, type: 2 }], days, '单周', '双周', '未提供')[0];
  assert.deepEqual([strange.day, strange.weeks], ['9', '1-4 双周']);
});

test('确认页排查包区域默认收起，新的抓取会重新收起', () => {
  assert.match(page, /@State confirmDiagnosticsExpanded: boolean = false;/);
  const area = member(page, 'ConfirmDiagnosticsBuilder');
  for (const key of ['jw_diag_success_expand', 'collapse', 'jw_diag_export_btn']) assert.ok(area.includes(`app.string.${key}`), key);
  assert.match(area, /\.enabled\(!this\.isApplying && this\.dumpProgress === null\)/);
  assert.match(area, /this\.DumpStatusBuilder\(\)/);
  assert.match(member(page, 'DumpStatusBuilder'), /this\.dumpOutcome/);
  assert.match(member(page, 'ConfigTextContent'), /this\.ConfirmDiagnosticsBuilder\(\)/);
  assert.match(member(page, 'ConfigDialogBuilder'), /btnEnabled: !this\.isApplying && this\.dumpProgress === null/);
  // 向已有课表加课时走导入预览，规则相同。
  assert.match(page, /diagnosticsExporting: this\.dumpProgress !== null,/);
  assert.match(page, /diagnosticsStatus: this\.dumpOutcome,/);
  assert.equal(sheet.match(/!this\.loading && !this\.diagnosticsExporting/g)?.length, 2, '两种外观的确认按钮');
  assert.match(member(sheet, 'onPreviewConfirm'), /if \(this\.diagnosticsExporting\) \{ return; \}/);
});

test('六种语言的新文案齐全，占位符一致', () => {
  const keys = ['jw_diag_school_action', 'jw_diag_capture', 'jw_diag_capture_hint', 'jw_diag_result_title',
    'jw_diag_result_summary', 'jw_diag_result_course', 'jw_diag_result_missing'];
  const table = (lang) => new Map(JSON.parse(fs.readFileSync(path.join(root, `entry/src/main/resources/${lang}/element/string.json`), 'utf8'))
    .string.map((item) => [item.name, item.value]));
  const base = table('base');
  const marks = (value) => (value.match(/%\d\$[sd]/g) ?? []).sort().join();
  for (const lang of ['base', 'zh_CN', 'zh_TW', 'ja_JP', 'en_US', 'es_ES']) {
    const texts = table(lang);
    for (const key of keys) {
      assert.ok(texts.get(key), `${lang} 缺少 ${key}`);
      assert.equal(marks(texts.get(key)), marks(base.get(key)), `${lang} ${key}`);
    }
  }
});

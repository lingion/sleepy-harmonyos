// 导入草稿续做行为测试：真实执行编解码器与页面方法，数据库、路由和系统组件用假对象。
// 不能代替真机验证。运行：node --test tools/harmony/jw-import-draft-parity.test.mjs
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

const { JwImportDraftCodec, DRAFT_PHASE_CONFIGURE_CONFIRM } = load('jw/JwImportDraft');
const { createJwSchoolInfo } = load('jw/JwSchoolInfo');
const school = createJwSchoolInfo('A', '甲校', 'https://jw.example/', 'wisedu', 'supported');

function snapshot(overrides = {}) {
  return Object.assign({
    school, courses: [], periods: [], termStartDate: '2026-09-07', tableName: '课表', smartConfigJson: '',
    phase: DRAFT_PHASE_CONFIGURE_CONFIRM, termWeekCount: 20, datedCourseOrigin: '', importSourceJson: '',
    selectedSgAdapterId: '', termWeekText: '20', comboScheduleJson: '', targetTableId: 0
  }, overrides);
}

// ─── 编解码 ───────────────────────────────────────────────

test('只填一半或先后颠倒的节次时间随草稿原样保留，节号非法仍整体拒绝', () => {
  const periods = [
    { node: 1, start: '08:00', end: '' },
    { node: 2, start: '', end: '09:40' },
    { node: 3, start: '11:00', end: '10:00' },
    { node: 4, start: '8:', end: '' }
  ];
  const decoded = JwImportDraftCodec.fromJson(JwImportDraftCodec.toJson(snapshot({ periods })));
  assert.deepEqual(decoded?.periods, periods);
  assert.equal(JwImportDraftCodec.fromJson(
    JwImportDraftCodec.toJson(snapshot({ periods: [{ node: 0, start: '08:00', end: '08:45' }] }))), null);
});

test('目标课表随草稿保存；新课表导入与旧草稿读出为 0', () => {
  assert.equal(JwImportDraftCodec.fromJson(JwImportDraftCodec.toJson(snapshot({ targetTableId: 7 }))).targetTableId, 7);
  const fresh = JwImportDraftCodec.toJson(snapshot());
  assert.equal(JSON.parse(fresh).targetTableId, undefined);
  assert.equal(JwImportDraftCodec.fromJson(fresh).targetTableId, 0);
  const negative = JSON.parse(fresh);
  negative.targetTableId = -3;
  assert.equal(JwImportDraftCodec.fromJson(JSON.stringify(negative)).targetTableId, 0);
});

test('恢复备份时目标课表换成新编号，没有对应课表就改为新建导入', () => {
  const stored = JwImportDraftCodec.toJson(snapshot({ targetTableId: 7 }));
  const ids = new Map([[7, 42]]);
  assert.equal(JSON.parse(JwImportDraftCodec.remapTargetTable(stored, ids)).targetTableId, 42);
  const dropped = JSON.parse(JwImportDraftCodec.remapTargetTable(stored, new Map()));
  assert.equal('targetTableId' in dropped, false);
  assert.equal(dropped.tableName, '课表');
  const fresh = JwImportDraftCodec.toJson(snapshot());
  assert.equal(JwImportDraftCodec.remapTargetTable(fresh, ids), fresh);
  assert.equal(JwImportDraftCodec.remapTargetTable('not json', ids), 'not json');
  assert.equal(JwImportDraftCodec.remapTargetTable('', ids), '');
});

// ─── 页面方法 ─────────────────────────────────────────────

const page = read('pages/imports/JwImportPage.ets');
const web = read('pages/imports/JwWebViewLoginScreen.ets');

/** 取出组件里的一个成员，从声明行到缩进两格的右花括号。 */
function member(source, name) {
  const lines = source.split('\n');
  const from = lines.findIndex((line) =>
    new RegExp(`^  (?:private |static |async )*${name}(?:\\(| = \\()`).test(line));
  assert.ok(from >= 0, `缺少方法 ${name}`);
  const to = lines.findIndex((line, index) => index >= from && /^  \};?$/.test(line));
  return lines.slice(from, to + 1).join('\n');
}

/** 用页面或组件的真实方法拼一个对象，依赖由 scope 提供。 */
function build(source, names, scope, self) {
  const keys = Object.keys(scope);
  const body = compile(`class Harness {\n${names.map((name) => member(source, name)).join('\n')}\n}\nmodule.exports = Harness;`);
  const module = { exports: {} };
  vm.runInThisContext(`(function(module,exports,${keys.join(',')}){${body}\n})`)(
    module, module.exports, ...keys.map((k) => scope[k]));
  return Object.assign(new module.exports(), self);
}

const settle = () => new Promise((resolve) => setTimeout(resolve, 5));
const context = { resourceManager: { getStringSync: (r) => r.id ?? r } };
const base = { getContext: () => context, $r: (id) => ({ id }), console: { log() {}, warn() {}, error() {} } };

/** 只保留草稿表的假仓储；failures 让前几次写入失败。 */
function draftStore(failures = 0) {
  const rows = new Map();
  const state = { rows, failures, inserts: 0 };
  class ScheduleRepository {
    async getImportDraft(id) { return rows.get(id) ?? null; }
    async saveImportDraft(row) {
      if (state.failures > 0) { state.failures--; throw new Error('disk full'); }
      state.inserts++;
      rows.set(row.id, row);
    }
    async updateImportDraft(row) { if (rows.has(row.id)) rows.set(row.id, row); }
    async deleteImportDraft(id) { rows.delete(id); }
  }
  class ImportDraftEntity { constructor(fields) { Object.assign(this, fields); } }
  return { state, ScheduleRepository, ImportDraftEntity };
}

function draftPage(store) {
  const log = { left: 0 };
  let next = 0;
  const self = build(page, ['checkpointDraft', 'keepDraftAndExit', 'persistSnapshot'], {
    ...base, ScheduleRepository: store.ScheduleRepository, ImportDraftEntity: store.ImportDraftEntity,
    JwImportDraftCodec: { toJson: () => '{}' }, util: { generateRandomUUID: () => `id-${++next}` }
  }, {
    draftId: '', pendingDraftId: '', db: {}, errorMsg: '', showExitConfirm: true,
    buildSnapshot: () => ({ school }), leavePage: () => { log.left++; }
  });
  return { self, log };
}

test('首次保留草稿写入失败后重试仍会新建，成功后才认领草稿编号', async () => {
  const store = draftStore(1);
  const { self, log } = draftPage(store);
  self.keepDraftAndExit();
  await settle();
  assert.deepEqual([self.draftId, log.left, store.state.rows.size], ['', 0, 0]);
  self.keepDraftAndExit();
  await settle();
  assert.deepEqual([self.draftId, log.left, [...store.state.rows.keys()]], ['id-1', 1, ['id-1']]);
});

test('连点两次保留草稿只生成一份', async () => {
  const store = draftStore();
  const { self } = draftPage(store);
  self.keepDraftAndExit();
  self.keepDraftAndExit();
  await settle();
  assert.equal(store.state.rows.size, 1);
});

test('已被删除的草稿不会被后续的自动保存写回来', async () => {
  const store = draftStore();
  const { self, log } = draftPage(store);
  self.draftId = 'gone';
  self.checkpointDraft();
  await settle();
  assert.equal(store.state.rows.size, 0);
  self.keepDraftAndExit();
  await settle();
  assert.deepEqual([store.state.rows.size, log.left], [0, 1]);
});

test('保存途中草稿被删除，迟到的自动保存同样不写回', async () => {
  const store = draftStore();
  const { self } = draftPage(store);
  self.draftId = 'gone';
  self.checkpointDraft();
  self.draftId = '';
  await settle();
  assert.equal(store.state.rows.size, 0);
});

test('确认目录提示时换了学校，不沿用上一所学校的适配器和导入来源', () => {
  const unverified = createJwSchoolInfo('B', '乙校', 'https://jw2.example/', 'wisedu', 'unverified');
  const run = (selectedSchool) => {
    const self = build(page, ['confirmCatalogNotice'], {
      ...base, isSchoolUnverified: () => true, schoolCanImport: () => true, Stage: { WebViewLogin: 1 }
    }, {
      catalogNoticeSchool: unverified, catalogNoticeForDiagnostics: false, selectedSchool, incomingDraftId: 'd',
      selectedSgAdapterId: 'old', importSourceJson: 'source', jwViewModel: { supportsProtocol: () => true }
    });
    self.confirmCatalogNotice();
    return [self.selectedSchool.name, self.selectedSgAdapterId, self.importSourceJson];
  };
  assert.deepEqual(run(school), ['乙校', '', '']);
  assert.deepEqual(run(null), ['乙校', '', '']);
  assert.deepEqual(run(unverified), ['乙校', 'old', 'source']);
});

test('网页里选定的适配器记入草稿；排错模式不记', () => {
  const run = (diagnosticSchool) => {
    let saves = 0;
    const self = build(page, ['onSgAdapterSelected'], base,
      { diagnosticSchool, selectedSgAdapterId: '', checkpointDraft: () => { saves++; } });
    self.onSgAdapterSelected('adapter-2');
    return [self.selectedSgAdapterId, saves];
  };
  assert.deepEqual(run(null), ['adapter-2', 1]);
  assert.deepEqual(run(school), ['', 0]);
  assert.match(page, /initialSgAdapterId: this\.diagnosticSchool !== null \? '' : this\.selectedSgAdapterId,/);
  assert.match(page, /onSgAdapterSelected: this\.onSgAdapterSelected,/);
});

test('进入网页时按草稿恢复适配器，编号失效时重新让用户选', () => {
  const restoreSource = read('jw/JwSgAssetBridge.ets').match(/static restoreChoice\([\s\S]*?\n  \}/)[0];
  const bridge = vm.runInThisContext(`(${compile(`class B { ${restoreSource} }
    function singleOrNull(list) { return list.length === 1 ? list[0] : null; }`)
    .replace(/^/, 'function(){')}; return B; })`)();
  const entries = [{ adapterId: 'a', importUrl: 'https://a/' }, { adapterId: 'b', importUrl: 'https://b/' }];
  const run = (list, initialSgAdapterId) => {
    const reported = [];
    const self = build(web, ['restoreSgAdapter'], { ...base, JwSgAssetBridge: bridge }, {
      sgAdapters: list, sgAdapterChoice: null, sgChooserVisible: false, initialSgAdapterId,
      currentUrl: 'school', webSourceUrl: 'school', isSg: () => true,
      onSgAdapterSelected: (id) => reported.push(id)
    });
    self.restoreSgAdapter();
    return [self.sgAdapterChoice?.adapterId ?? null, self.sgChooserVisible, self.webSourceUrl, reported];
  };
  assert.deepEqual(run(entries, 'b'), ['b', false, 'https://b/', ['b']]);
  assert.deepEqual(run(entries, 'gone'), [null, true, 'school', ['']]);
  assert.deepEqual(run(entries, ''), [null, true, 'school', ['']]);
  assert.deepEqual(run([entries[0]], ''), ['a', false, 'https://a/', ['a']]);
  assert.match(member(web, 'aboutToAppear'), /this\.restoreSgAdapter\(\);/);
  assert.match(member(web, 'onAdapterChosen'), /this\.onSgAdapterSelected\(entry\.adapterId\);/);
});

/** 执行页面的 restoreDraft：仓储里有一份草稿，目标课表是否还在由 tables 决定。 */
async function restore(draft, tables) {
  const calls = [];
  const self = build(page, ['restoreDraft'], {
    ...base, SleepyDatabase: { init: async () => ({}) },
    ScheduleRepository: class {
      async getImportDraft() { return { payloadJson: JwImportDraftCodec.toJson(draft) }; }
      async getTable(id) { return tables.includes(id) ? { id } : null; }
    },
    JwImportDraftCodec, DRAFT_PHASE_CONFIGURE_CONFIRM, requiresSchoolConfirmation: () => false,
    ImportTimeSlotRow: class {}, TimeSlotRow: class {}, resolveAutoPeriodConfig: () => ({}),
    SmartPeriodConfig: class { static fromJson() { return null; } }, buildTimeJsonFromRows: () => '[]',
    JwImportPage: { maxEndWeekText: () => '' }, Stage: { SelectSchool: 0, WebViewLogin: 1, ConfigureConfirm: 2 }
  }, {
    targetTableId: 0, stage: 0, jwViewModel: { toCourseEntities: () => ['course'] },
    showConfigDialog: () => calls.push('config'), openCourseSelection: () => calls.push('selection')
  });
  await self.restoreDraft('d');
  return [self.targetTableId, self.stage, calls, self.activeImport];
}

test('续做导入到已有课表的草稿先勾选再预览；课表已删则改为新建', async () => {
  const draft = snapshot({ targetTableId: 7 });
  assert.deepEqual(await restore(draft, [7]), [7, 2, ['selection'], true]);
  assert.deepEqual(await restore(draft, []), [0, 2, ['config'], true]);
  assert.deepEqual(await restore(snapshot(), [7]), [0, 2, ['config'], true]);
});

/** 执行页面的收口方法，记录删草稿、标记成功、弹报告的先后。 */
function finishPage(unverified) {
  const events = [];
  const self = build(page, ['finishOrReport', 'completeImport'], {
    ...base, touchRecentJwSchool() {}, isSchoolUnverified: () => unverified,
    STORAGE_KEY_JW_IMPORT_WRITTEN: 'jwImportWritten',
    AppStorage: { setOrCreate: (key, value) => events.push(`${key}=${value}`) },
    ScheduleRepository: class { async deleteImportDraft(id) { events.push(`delete ${id}`); } }
  }, { draftId: 'd1', db: {}, activeImport: true, scheduleLeave: () => events.push('leave') });
  Object.defineProperty(self, 'reportDialogSchool', { set: (value) => events.push(value ? 'report' : 'close') });
  return { self, events };
}

test('课程写入后先删草稿再弹未验证学校的报告，停在弹窗上离开也不会重复导入', async () => {
  const { self, events } = finishPage(true);
  await self.finishOrReport(school);
  assert.deepEqual(events, ['jwImportWritten=true', 'delete d1', 'report']);
  assert.deepEqual([self.draftId, self.activeImport, self.importFinished ?? false], ['', false, false]);
});

test('已验证学校写入后删草稿并离开', async () => {
  const { self, events } = finishPage(false);
  await self.finishOrReport(school);
  assert.deepEqual(events, ['jwImportWritten=true', 'delete d1', 'leave']);
  assert.deepEqual([self.draftId, self.activeImport, self.importFinished], ['', false, true]);
});

function exitPage(patch) {
  const self = build(page, ['requestExit', 'onCourseSelectionDismissed'], { ...base, Stage: { SelectSchool: 0 } }, {
    isApplying: false, updateTable: false, activeImport: true, incomingDraftId: '', showExitConfirm: false,
    left: 0, leavePage() { this.left++; }, ...patch
  });
  return self;
}

test('新抓取到课程后离开同样询问保留草稿；更新模式与未抓取时直接离开', () => {
  const ask = (patch) => {
    const self = exitPage(patch);
    self.requestExit();
    return [self.showExitConfirm, self.left];
  };
  assert.deepEqual(ask({}), [true, 0]);
  assert.deepEqual(ask({ updateTable: true }), [false, 1]);
  assert.deepEqual(ask({ activeImport: false }), [false, 1]);
  assert.deepEqual(ask({ isApplying: true }), [false, 0]);
});

test('关掉课程勾选按离开处理，已解析的课程保留', () => {
  const self = exitPage({ showCourseSelection: true, stage: 2, parsedCourses: [1, 2], selectedCourses: [1] });
  self.onCourseSelectionDismissed();
  assert.deepEqual([self.showCourseSelection, self.showExitConfirm, self.stage, self.parsedCourses, self.selectedCourses],
    [false, true, 2, [1, 2], []]);
});

// ─── 添加课表页的草稿入口 ─────────────────────────────────

const sheetSource = read('components/ImportDraftSheet.ets');
const addPageSource = read('pages/imports/AddTablePage.ets');

/** 假的草稿表：订阅后要调 emit 才回数据，好观察读到之前的状态。 */
function draftDao(rows) {
  const dao = {
    rows, listeners: [], deleted: [],
    observeAll(onChange) {
      dao.listeners.push(onChange);
      return () => { dao.listeners = dao.listeners.filter((l) => l !== onChange); };
    },
    emit() { dao.listeners.forEach((l) => l(dao.rows.slice())); },
    async deleteById(id) {
      dao.deleted.push(id);
      dao.rows = dao.rows.filter((r) => r.id !== id);
      dao.emit();
    }
  };
  return dao;
}

const draftRow = (id, name, updatedAt) => ({
  id, updatedAt, payloadJson: JwImportDraftCodec.toJson(snapshot({ school: { ...school, name } }))
});

function draftSheet(dao, self = {}) {
  const calls = { dismissed: 0, handler: null };
  const sheet = build(sheetSource,
    ['aboutToAppear', 'aboutToDisappear', 'load', 'showRows', 'handleBack', 'askDelete', 'confirmDelete'],
    { ...base, JwImportDraftCodec, SleepyDatabase: { init: async () => ({ importDraftDao: dao }) } },
    {
      drafts: [], loaded: false, pendingDelete: null, database: null, unsubscribe: null, closed: false,
      onDismiss: () => { calls.dismissed++; },
      registerBackHandler: (handler) => { calls.handler = handler; },
      ...self
    });
  return { sheet, calls };
}

test('草稿列表读到之前不当作空；读不出的不列出，顺序跟数据库一致，离开时退订', async () => {
  const dao = draftDao([draftRow('new', '新校', 2000), { id: 'broken', updatedAt: 1500, payloadJson: '{}' },
    draftRow('old', '旧校', 1000)]);
  const { sheet } = draftSheet(dao);
  sheet.aboutToAppear();
  await settle();
  assert.equal(sheet.loaded, false);
  dao.emit();
  assert.equal(sheet.loaded, true);
  assert.deepEqual(sheet.drafts.map((d) => [d.id, d.schoolName, d.savedAt]), [['new', '新校', 2000], ['old', '旧校', 1000]]);
  sheet.aboutToDisappear();
  assert.equal(dao.listeners.length, 0);
});

test('数据库还没打开就关掉列表时不留订阅', async () => {
  const dao = draftDao([]);
  const { sheet } = draftSheet(dao);
  sheet.aboutToAppear();
  sheet.aboutToDisappear();
  await settle();
  assert.equal(dao.listeners.length, 0);
});

test('删除要确认：返回键先关确认框再关列表，确认后只删这一份且列表不关', async () => {
  const dao = draftDao([draftRow('a', '甲', 2000), draftRow('b', '乙', 1000)]);
  const { sheet, calls } = draftSheet(dao);
  sheet.aboutToAppear();
  await settle();
  dao.emit();
  sheet.askDelete(sheet.drafts[1]);
  assert.equal(calls.handler(), true);
  assert.equal(sheet.pendingDelete, null);
  assert.equal(calls.dismissed, 0);
  assert.deepEqual(dao.deleted, []);
  sheet.askDelete(sheet.drafts[1]);
  sheet.confirmDelete();
  await settle();
  assert.deepEqual(dao.deleted, ['b']);
  assert.deepEqual(sheet.drafts.map((d) => d.id), ['a']);
  assert.equal(calls.dismissed, 0);
  assert.equal(calls.handler(), true);
  assert.equal(calls.dismissed, 1);
});

test('保存时间按应用语言写成日期加时分秒', () => {
  const seen = [];
  const sheet = build(sheetSource, ['localeTag', 'savedAtText'], {
    ...base,
    getContext: () => ({ resourceManager: { getStringSync: (id, text) => `${id}|${text}` } }),
    i18n: { System: { getAppPreferredLanguage: () => 'en', getSystemRegion: () => 'US' } },
    intl: { DateTimeFormat: class {
      constructor(tag, options) { seen.push(tag, options); }
      format() { return 'WHEN'; }
    } }
  }, {});
  assert.equal(sheet.savedAtText(0), 'app.string.import_draft_saved_at|WHEN');
  assert.equal(seen[0], 'en-US');
  assert.deepEqual(seen[1], { year: 'numeric', month: 'short', day: 'numeric',
    hour: '2-digit', minute: '2-digit', second: '2-digit' });
});

function addPage(self = {}) {
  const pushed = [];
  const store = new Map();
  let imported = 0;
  let reads = 0;
  const page = build(addPageSource, ['onPageShow', 'onBackPress', 'restoreDraft', 'finishDraftImport'], {
    ...base,
    AppStorage: { get: (k) => store.get(k), setOrCreate: (k, v) => store.set(k, v) },
    STORAGE_KEY_JW_IMPORT_WRITTEN: 'jwImportWritten',
    JW_IMPORT_PAGE_URL: 'pages/imports/JwImportPage',
    router: { pushUrl: async (options) => { pushed.push(options); } }
  }, {
    showDrafts: true, jwImportLaunched: true, draftImportLaunched: false,
    draftBackHandler: null, sheetBackHandler: null,
    onImported: () => { imported++; },
    readRouterParams: async () => { reads++; },
    ...self
  });
  return { page, pushed, store, imported: () => imported, reads: () => reads };
}

test('续做草稿打开导入页；没写入就留在添加页，写入后只关闭一次', () => {
  const { page, pushed, store, imported } = addPage();
  store.set('jwImportWritten', true);
  page.restoreDraft('d1');
  assert.deepEqual(pushed, [{ url: 'pages/imports/JwImportPage', params: { draftId: 'd1' } }]);
  assert.equal(page.showDrafts, false);
  assert.equal(page.jwImportLaunched, false);
  assert.equal(store.get('jwImportWritten'), false);
  page.onPageShow();
  assert.equal(imported(), 0);

  page.restoreDraft('d1');
  store.set('jwImportWritten', true);
  page.onPageShow();
  page.onPageShow();
  assert.equal(imported(), 1);
  assert.equal(store.get('jwImportWritten'), false);
});

test('添加页返回键先交给草稿列表，列表没开时才交给导入面板', () => {
  const order = [];
  const { page } = addPage({
    draftBackHandler: () => { order.push('drafts'); return true; },
    sheetBackHandler: () => { order.push('sheet'); return false; }
  });
  assert.equal(page.onBackPress(), true);
  page.showDrafts = false;
  assert.equal(page.onBackPress(), false);
  assert.deepEqual(order, ['drafts', 'sheet']);
});

test('草稿入口挂在添加页顶栏右侧，液态玻璃用圆角图标', () => {
  assert.match(addPageSource, /actions: \(\): void => \{ this\.DraftAction\(\); \}/);
  assert.match(addPageSource, /ic_inventory_2_rounded'\) : \$r\('app\.media\.ic_inventory_2'\)/);
  assert.match(addPageSource, /accessibilityText\(\$r\('app\.string\.import_drafts'\)\)/);
  assert.match(sheetSource, /ic_restore_rounded'\) : \$r\('app\.media\.ic_restore'\)/);
  assert.match(sheetSource, /ic_delete_rounded'\) : \$r\('app\.media\.ic_delete'\)/);
  for (const icon of ['ic_inventory_2', 'ic_inventory_2_rounded', 'ic_restore', 'ic_restore_rounded']) {
    assert.ok(fs.existsSync(path.join(ETS, `../resources/base/media/${icon}.svg`)), icon);
  }
});

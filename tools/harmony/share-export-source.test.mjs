// 分享弹窗与导出页交给编码器的内容: 绑定独立作息表时按当天生效的作息导出。
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = path.join(ROOT, 'entry/src/main/ets');

const transpile = (source) => ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
}).outputText;

const cache = new Map();
function load(file) {
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const stubs = {
    '@kit.AbilityKit': {},
    '../utils/AppPrefs': { prefsContextOrNull: () => null },
    './AppPrefs': { prefsContextOrNull: () => null },
  };
  const requireLocal = (id) => {
    if (stubs[id]) return stubs[id];
    assert.ok(id.startsWith('.'), `缺少替身: ${id}`);
    return load(`${path.resolve(path.dirname(file), id)}.ets`);
  };
  vm.runInThisContext(`(function(require,module,exports){${transpile(fs.readFileSync(file, 'utf8'))}\n})`,
    { filename: file })(requireLocal, module, module.exports);
  return module.exports;
}

const exporter = load(path.join(ETS, 'parser/SleepyNativeExporter.ets'));
const parser = load(path.join(ETS, 'parser/SleepyNativeParser.ets'));
const { CourseEntity, TimeTableEntity } = load(path.join(ETS, 'model/ScheduleData.ets'));
const source = () => load(path.join(ETS, 'parser/ExportSource.ets'));

const BASE = '[{"node":1,"start":"08:00","end":"08:45"}]';
const TODAY = '[{"node":1,"start":"08:30","end":"09:15"}]';
const bound = { id: 7, name: '独立作息', nodesPerDay: 10, timeJson: BASE, smartConfigJson: '',
  effectiveTimeJson: () => TODAY };
const table = () => new TimeTableEntity({ id: 1, name: '表', startDate: '2026-09-07', maxWeek: 20,
  nodesPerDay: 12, timeJson: BASE, periodTableId: 7 });
const course = () => new CourseEntity({ courseName: '高数', day: 1, startNode: 1, step: 1,
  startWeek: 1, endWeek: 16 });

/** 从组件源码里取一个方法的完整文字 */
function method(file, name) {
  const text = fs.readFileSync(path.join(ETS, file), 'utf8');
  const match = new RegExp(`\\n  private (async )?${name}\\(`).exec(text);
  assert.ok(match, `${file} 缺少 ${name}`);
  return text.slice(match.index, text.indexOf('\n  }\n', match.index) + 4);
}

/** 只装载指定方法, 依赖全部由替身注入 */
function component(file, names, globals) {
  const code = transpile(`class Subject {\n${names.map((n) => method(file, n)).join('\n')}\n}`);
  return new (new Function(...Object.keys(globals), `${code}\nreturn Subject;`)(...Object.values(globals)))();
}

function globals(log, overrides = {}) {
  return {
    getContext: () => ({ resourceManager: { getStringSync: (name) => name } }),
    $r: (id) => Object.assign(String(id).replace('app.string.', ''), {}),
    promptAction: { showToast: (o) => log.toasts.push(String(o.message)) },
    console: { error: () => {} },
    SleepyDatabase: { init: async () => ({}) },
    ScheduleRepository: class { async getPeriodTable(id) { assert.equal(id, 7); return bound; } },
    ExportSource: source().ExportSource,
    SHARE_LINK_TOO_LARGE: 'TOO_LARGE',
    periodExportOf: source().periodExportOf,
    safeExportFileName: (n) => n,
    exportStamp: () => 'S',
    exportNativeFile: exporter.exportNativeFile,
    exportNativeShareText: exporter.exportNativeShareText,
    exportWakeUpJson: (t) => t.timeJson,
    exportIcs: (t) => t.timeJson,
    getHolidayTransfers: () => [],
    encodeScheduleLink: async (...args) => { log.link = args; return 'LINK'; },
    ...overrides,
  };
}

const SHEET = 'components/ShareScheduleSheet.ets';
const SHEET_METHODS = ['stamp', 'tableName', 'exportSource', 'exportFailed', 'shareNative', 'shareText',
  'exportJson', 'exportIcsFile', 'shareWebLink'];

function sheet(log, overrides) {
  const subject = component(SHEET, SHEET_METHODS, globals(log, overrides));
  subject.table = table();
  subject.courses = [course()];
  subject.saveFile = async (name, content) => log.files.push({ name, content });
  subject.copyText = async (content) => log.copied.push(content);
  return subject;
}
const newLog = () => ({ toasts: [], files: [], copied: [], link: null });

/** 分享文本去掉外层标记后按正文解析 */
const parseShare = (text) => {
  const body = text.split('<<<SLEEPY-BEGIN>>>\n')[1]?.split('\n<<<SLEEPY-END>>>')[0] ?? text;
  return parser.parseNative(body, 0, '', body);
};
const assertDayEffective = (text) => {
  const result = parseShare(text);
  assert.equal(result.timeJson, TODAY);
  assert.equal(result.nodesPerDay, 10);
  assert.ok(result.periodTable, '缺少 P 区块');
  assert.equal(result.periodTable.sourceId, 7);
  assert.equal(result.periodTable.timeJson, TODAY);
};

test('分享弹窗的原生格式存成 .sleepy 文件, 节次与 P 区块按当天生效的作息', async () => {
  const log = newLog();
  await sheet(log).shareNative();
  assert.equal(log.copied.length, 0);
  assert.match(log.files[0].name, /^sleepy_表_\d{8}_\d{6}\.sleepy$/);
  assert.match(log.files[0].content, /\nz\|chk=crc32:[0-9a-f]{8}$/);
  assertDayEffective(log.files[0].content);
});

test('分享弹窗的分享文本带 P 区块', async () => {
  const log = newLog();
  await sheet(log).shareText();
  assertDayEffective(log.copied[0]);
});

test('分享弹窗的网页链接带当天生效的节次与 P 区块', async () => {
  const log = newLog();
  await sheet(log).shareWebLink();
  assert.equal(log.link[3], 10);
  assert.equal(log.link[4], TODAY);
  assert.equal(log.link[6].timeJson, TODAY);
});

test('分享弹窗的 JSON 与 ICS 用当天生效的节次', async () => {
  const log = newLog();
  const subject = sheet(log);
  await subject.exportJson();
  await subject.exportIcsFile();
  assert.deepEqual(log.files.map((f) => f.content), [TODAY, TODAY]);
});

test('读取绑定作息失败时各入口都提示导出失败', async () => {
  const log = newLog();
  const subject = sheet(log, { SleepyDatabase: { init: async () => { throw new Error('db'); } } });
  await subject.shareNative();
  await subject.shareText();
  await subject.exportJson();
  await subject.exportIcsFile();
  assert.deepEqual(log.toasts, ['export_failed', 'export_failed', 'export_failed', 'export_failed']);
  assert.equal(log.files.length + log.copied.length, 0);
});

test('写文件失败提示导出失败', async () => {
  const log = newLog();
  const subject = component(SHEET, ['saveFile'], globals(log, {
    picker: { DocumentViewPicker: class { async save() { throw new Error('io'); } } },
  }));
  await subject.saveFile('a.sleepy', 'x');
  assert.deepEqual(log.toasts, ['export_failed']);
});

function page(log) {
  const subject = component('pages/ExportPage.ets', ['currentBoundPeriodExport', 'doShareNativeText'], globals(log));
  subject.coursesReady = async () => true;
  subject.currentBoundPeriodTable = () => bound;
  subject.hydratedTable = () => table().withPeriodFields(10, TODAY, '');
  subject.courses = [course()];
  subject.copyExportText = async (content) => log.copied.push(content);
  return subject;
}

test('导出页的 P 区块带当天生效的节次', () => {
  assert.equal(page(newLog()).currentBoundPeriodExport().timeJson, TODAY);
});

test('导出页的分享文本带 P 区块', async () => {
  const log = newLog();
  await page(log).doShareNativeText();
  assertDayEffective(log.copied[0]);
});

const failing = (message) => ({ encodeScheduleLink: async () => { throw new Error(message); } });

test('链接超长时弹窗与导出页都提示改用文件分享', async () => {
  const fromSheet = newLog();
  await sheet(fromSheet, failing('TOO_LARGE')).shareWebLink();
  const fromPage = newLog();
  const subject = component('pages/ExportPage.ets', ['doShareWebLink'], globals(fromPage, failing('TOO_LARGE')));
  subject.coursesReady = async () => true;
  subject.hydratedTable = () => table();
  subject.currentBoundPeriodExport = () => null;
  subject.toastResource = (r) => fromPage.toasts.push(String(r));
  await subject.doShareWebLink();
  assert.deepEqual(fromSheet.toasts, ['export_link_too_large']);
  assert.deepEqual(fromPage.toasts, ['export_link_too_large']);
  assert.equal(fromSheet.copied.length, 0);
});

test('链接生成的其他失败: 弹窗提示导出失败, 导出页提示生成链接失败', async () => {
  const fromSheet = newLog();
  await sheet(fromSheet, failing('crypto')).shareWebLink();
  const fromPage = newLog();
  const subject = component('pages/ExportPage.ets', ['doShareWebLink'], globals(fromPage, failing('crypto')));
  subject.coursesReady = async () => true;
  subject.hydratedTable = () => table();
  subject.currentBoundPeriodExport = () => null;
  subject.toastResource = (r) => fromPage.toasts.push(String(r));
  await subject.doShareWebLink();
  assert.deepEqual(fromSheet.toasts, ['export_failed']);
  assert.deepEqual(fromPage.toasts, ['share_link_generate_failed']);
});

test('超长链接提示的六种语言文案与安卓一致', () => {
  const dirs = { base: 'values', zh_CN: 'values-zh-rCN', zh_TW: 'values-zh-rTW', en_US: 'values-en',
    es_ES: 'values-es', ja_JP: 'values-ja' };
  for (const [locale, dir] of Object.entries(dirs)) {
    const items = JSON.parse(fs.readFileSync(
      path.join(ROOT, `entry/src/main/resources/${locale}/element/string.json`), 'utf8')).string;
    const xml = execFileSync('git', ['-C', process.env.SLEEPY_ANDROID_ROOT, 'show', `github/main:app/src/main/res/${dir}/strings.xml`],
      { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
    const android = /name="export_link_too_large">([^<]*)</.exec(xml)?.[1];
    assert.ok(android, `安卓 ${dir} 缺少文案`);
    assert.equal(items.find((x) => x.name === 'export_link_too_large')?.value, android, locale);
  }
});

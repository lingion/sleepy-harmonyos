import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
import test from 'node:test';
import { execFileSync } from 'node:child_process';

/**
 * 教务诊断文案映射契约测试 — 对齐 Android ui/screen/imports/JwImportDiagnostics.kt
 * 的 internal object DiagMapper。Android 基线固定为 github/main, 从 git 对象库直读,
 * 不受 Android 工作树漂移影响。
 */
const androidRoot = process.env.SLEEPY_ANDROID_ROOT ?? '/Users/lingion_k/sleepy';
const baseline = process.env.SLEEPY_ANDROID_REVISION ||
  execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const diagnosticsSource = execFileSync('git',
  ['-C', androidRoot, 'show', `${baseline}:app/src/main/java/com/lingion/sleepy/ui/screen/imports/JwImportDiagnostics.kt`],
  { encoding: 'utf8' });
const protocolSource = execFileSync('git',
  ['-C', androidRoot, 'show', `${baseline}:app/src/main/java/com/lingion/sleepy/data/jw/JwProtocol.kt`],
  { encoding: 'utf8' });

function load(relative, imports = {}) {
  const javascript = ts.transpileModule(fs.readFileSync(relative, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const exports = {};
  vm.runInNewContext(javascript, {
    exports, require: name => {
      assert.ok(name in imports, `Unexpected runtime dependency ${name}`);
      return imports[name];
    }, console, String, Number, parseInt, isNaN, Array, Object, JSON
  });
  return exports;
}

const diagConstants = load('entry/src/main/ets/jw/JwParseDiagnostics.ets', {
  './JwSchoolInfo': {}, './JwProtocol': { JwProtocol: {} }, './SimpleHtml': {
    parseHtml: () => { throw new Error('not needed'); }
  }
});
const mapper = load('entry/src/main/ets/jw/JwDiagMapper.ets', {
  '@kit.LocalizationKit': { resourceManager: {} },
  './JwSchoolInfo': {},
  './JwProtocol': { JwProtocol: {
    TYPE_QZ: 'qz', TYPE_QZ_OLD: 'qz_old', TYPE_QZ_CRAZY: 'qz_crazy',
    TYPE_QZ_BR: 'qz_br', TYPE_QZ_WITH_NODE: 'qz_with_node'
  } },
  './JwParseDiagnostics': diagConstants
});
const JwDiagMapper = mapper.JwDiagMapper;

/** 从 Kotlin DiagMapper.mapImpl 抠出校园网 hint 分支里的 URL 条件 (按出现顺序)。 */
function androidCampusConditions() {
  const start = diagnosticsSource.indexOf('val schoolHint = when {');
  assert.ok(start > 0, 'Android DiagMapper schoolHint block not found');
  const block = diagnosticsSource.slice(start, diagnosticsSource.indexOf('school.type in setOf', start));
  const conditions = [];
  for (const match of block.matchAll(/school\.url\.contains\("([^"]+)"\)/g)) {
    conditions.push({ op: 'contains', needle: match[1] });
  }
  for (const match of block.matchAll(/school\.url\s*==\s*"([^"]+)"/g)) {
    conditions.push({ op: '==', needle: match[1] });
  }
  assert.ok(conditions.length >= 20, `expected 20+ campus URL conditions, got ${conditions.length}`);
  return conditions;
}

test('campus-only school list matches Android DiagMapper exactly', () => {
  const android = androidCampusConditions();
  const equals = android.filter(item => item.op === '==').map(item => item.needle.replace(/^"|"$/g, ''));
  const contains = android.filter(item => item.op === 'contains').map(item => item.needle);
  // Android 只有一条整 URL 精确匹配 (四川大学门户域)
  assert.deepEqual(equals, ['https://scu.edu.cn/']);
  assert.ok(contains.length >= 24, `unexpected substring list size ${contains.length}`);
  for (const needle of contains) {
    assert.ok(JwDiagMapper.isCampusOnlySchool(`https://${needle}/x`) === true,
      `harmony misses Android campus domain ${needle}`);
  }
  assert.ok(JwDiagMapper.isCampusOnlySchool('https://scu.edu.cn/') === true,
    'harmony misses Android exact portal URL');
  assert.ok(JwDiagMapper.isCampusOnlySchool('https://scu.edu.cn/x') === false,
    'harmony must keep scu.edu.cn as exact match like Android');
  // 名单外学校不得命中
  assert.ok(JwDiagMapper.isCampusOnlySchool('https://elective.pku.edu.cn/xx') === false,
    'harmony triggers campus hint for a school Android does not');
});

test('QiangZhi family set matches Android setOf', () => {
  const start = diagnosticsSource.indexOf('school.type in setOf(');
  assert.ok(start > 0, 'Android QZ setOf block not found');
  const block = diagnosticsSource.slice(start, diagnosticsSource.indexOf(')', diagnosticsSource.indexOf('QZ_OLD', start)));
  const members = [...block.matchAll(/JwProtocol\.(TYPE_QZ[A-Z_]*)/g)].map(m => m[1]);
  assert.deepEqual(members, ['TYPE_QZ', 'TYPE_QZ_CRAZY', 'TYPE_QZ_BR', 'TYPE_QZ_WITH_NODE', 'TYPE_QZ_OLD']);
  const harmonyQz = ['qz', 'qz_crazy', 'qz_br', 'qz_with_node', 'qz_old'];
  for (const type of harmonyQz) {
    assert.ok(JwDiagMapper.isQiangZhiFamily(type), `harmony misses QZ member ${type}`);
  }
  // Android 集合不含 qz_single_node / qz_njust / qz_wit / qz_ecust / qz_ahut
  for (const type of ['qz_single_node', 'qz_njust', 'qz_wit', 'qz_ecust', 'qz_ahut']) {
    assert.ok(JwDiagMapper.isQiangZhiFamily(type) === false,
      `harmony treats non-Android QZ variant ${type} as campus hint trigger`);
  }
  assert.ok(JwDiagMapper.isQiangZhiFamily(null) === false);
});

test('campus hint wins over QiangZhi hint exactly like Android when-ordering', () => {
  // 广州医科大学 = 强智协议 + 命中校园网名单 → Android 第一分支先命中, 走校园网文案
  const school = { name: '广州医科大学', url: 'https://jwgl.gzhmu.edu.cn/jwglxt', type: 'qz' };
  assert.ok(JwDiagMapper.isCampusOnlySchool(school.url));
  assert.ok(JwDiagMapper.isQiangZhiFamily(school.type));
  const rm = { getStringByNameSync: key => `R:${key}` };
  const text = JwDiagMapper.map(rm, diagConstants.DIAG_SESSION_EXPIRED, [], school);
  assert.equal(text, `R:jw_diag_session_expired\n\nR:jw_diag_campus_vpn_hint`);
});

test('hint fallbacks and simplified resources both equal the Kotlin constants', () => {
  // Android 读的是 Kotlin 字面量。鸿蒙按语言取资源, 简体值必须与字面量逐字相同, 取不到时退回字面量。
  const zh = new Map(JSON.parse(fs.readFileSync('entry/src/main/resources/zh_CN/element/string.json', 'utf8'))
    .string.map(item => [item.name, item.value]));
  assert.equal(zh.get('jw_diag_campus_vpn_hint'), JwDiagMapper.CAMPUS_VPN_HINT);
  assert.equal(zh.get('jw_diag_qz_vpn_hint'), JwDiagMapper.QZ_VPN_HINT);
  assert.equal(JwDiagMapper.CAMPUS_VPN_HINT,
    '该校教务系统仅校内可访问。若在校外，请先连接校园网或 VPN 后再试');
  assert.equal(JwDiagMapper.QZ_VPN_HINT,
    '若强智教务长时间无法加载，多为会话被踢或校外网络限制，请重新登录或换网络');
  const campus = diagnosticsSource.match(/"该校教务系统[^"]*"/);
  const qz = diagnosticsSource.match(/"若强智教务[^"]*"/);
  assert.ok(campus && qz, 'Android hard-coded hint literals disappeared');
  assert.equal(campus[0].slice(1, -1), JwDiagMapper.CAMPUS_VPN_HINT);
  assert.equal(qz[0].slice(1, -1), JwDiagMapper.QZ_VPN_HINT);
});

test('category to resource key mapping is complete and one-to-one', () => {
  const pairs = [
    ['SESSION_EXPIRED', 'jw_diag_session_expired'],
    ['NO_TABLE_CONTAINER', 'jw_diag_no_container'],
    ['HEADER_NO_NODE', 'jw_diag_header_no_node'],
    ['IMAGE_OR_EMPTY_CELLS', 'jw_diag_image_cells'],
    ['EMPTY_SEMESTER', 'jw_diag_empty_semester'],
    ['WRONG_PROTOCOL', 'jw_diag_wrong_protocol'],
    ['UNKNOWN_EMPTY', 'jw_diag_unknown_empty']
  ];
  assert.equal(pairs.length, 7);
  const seen = new Set();
  for (const [category, key] of pairs) {
    assert.equal(JwDiagMapper.categoryKey(category), key);
    assert.ok(!seen.has(key));
    seen.add(key);
    const androidRes = new RegExp(`R\\.string\\.${key}\\b`);
    assert.ok(androidRes.test(diagnosticsSource), `Android no longer maps ${category} to ${key}`);
  }
});

test('UNKNOWN_EMPTY echoes at most five features joined by slash in full-width brackets', () => {
  const features = ['kbtable', 'img_in_table', 'vpn', 'form_action', 'node_header', 'sixth', 'seventh'];
  assert.equal(JwDiagMapper.featureText(features), 'kbtable/img_in_table/vpn/form_action/node_header');
  assert.equal(JwDiagMapper.featureText([]), '');
  const rm = { getStringByNameSync: (key, ...args) => `R:${key}:${args.join('|')}` };
  const school = { name: '北京大学', url: 'https://elective.pku.edu.cn', type: 'pku' };
  const text = JwDiagMapper.map(rm, diagConstants.DIAG_UNKNOWN_EMPTY, features, school);
  assert.ok(text.startsWith('R:jw_diag_unknown_empty:北京大学|kbtable/img_in_table/vpn/form_action/node_header'));
  assert.ok(text.endsWith('）'), `full-width close bracket missing: ${text}`);
  assert.ok(text.includes('）') && !text.includes(')'), 'ASCII brackets must not replace Android full-width');
});

test('non-unknown categories take only the school name and append no brackets', () => {
  const rm = { getStringByNameSync: (key, ...args) => `R:${key}:${args.join('|')}` };
  const school = { name: '临沂大学', url: 'http://jwgl.lyu.edu.cn/jwglxt', type: 'zf_new' };
  for (const category of [diagConstants.DIAG_NO_TABLE_CONTAINER, diagConstants.DIAG_HEADER_NO_NODE,
    diagConstants.DIAG_IMAGE_OR_EMPTY_CELLS, diagConstants.DIAG_EMPTY_SEMESTER,
    diagConstants.DIAG_WRONG_PROTOCOL]) {
    const text = JwDiagMapper.map(rm, category, ['should-be-ignored'], school);
    assert.ok(text.startsWith(`R:jw_diag_`), text);
    assert.ok(text.endsWith('R:jw_diag_campus_vpn_hint:'), `${category} lost the campus hint`);
    assert.ok(!text.includes('should-be-ignored'), `${category} must not echo features`);
    assert.equal((text.match(/\n\n/g) || []).length, 1, `${category} hint separator count`);
  }
});

test('seven categories render seven distinct strings like the Android unit test', () => {
  const rm = { getStringByNameSync: (key, ...args) => `${key}/${args.join('|')}` };
  const school = { name: '临沂大学', url: 'http://jwgl.lyu.edu.cn/jwglxt', type: 'zf_new' };
  const cats = [diagConstants.DIAG_SESSION_EXPIRED, diagConstants.DIAG_NO_TABLE_CONTAINER,
    diagConstants.DIAG_HEADER_NO_NODE, diagConstants.DIAG_IMAGE_OR_EMPTY_CELLS,
    diagConstants.DIAG_EMPTY_SEMESTER, diagConstants.DIAG_WRONG_PROTOCOL, diagConstants.DIAG_UNKNOWN_EMPTY];
  const seen = new Set();
  for (const cat of cats) {
    const msg = JwDiagMapper.map(rm, cat, ['test'], school);
    assert.ok(msg.trim().length > 0);
    assert.ok(seen.has(msg) === false, `${cat} message duplicated`);
    seen.add(msg);
  }
});

test('diagnosis resource keys exist in all six harmony locales with one placeholder shape', () => {
  const locales = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
  const keys = ['jw_diag_session_expired', 'jw_diag_no_container', 'jw_diag_header_no_node',
    'jw_diag_image_cells', 'jw_diag_empty_semester', 'jw_diag_wrong_protocol', 'jw_diag_unknown_empty',
    'jw_err_empty_semester', 'jw_thu_skipped_courses', 'jw_parse_failed', 'jw_parse_failed_hint'];
  for (const key of keys) {
    for (const locale of locales) {
      const file = `entry/src/main/resources/${locale}/element/string.json`;
      const items = JSON.parse(fs.readFileSync(file, 'utf8')).string;
      const hit = items.find(item => item.name === key);
      assert.ok(hit !== undefined, `${key} missing in ${locale}`);
      const positional = [...hit.value.matchAll(/%(\d)\$/g)].map(m => m[1]);
      assert.ok(new Set(positional).size === positional.length,
        `${key}/${locale} repeats a positional index`);
      if (key !== 'jw_parse_failed_hint' && key !== 'jw_err_empty_semester') {
        assert.ok(positional.length >= 1, `${key}/${locale} lost its placeholder`);
      }
    }
  }
  // 诊断文案必须带学校名占位, 否则等于 Android 丢失校名上下文
  const base = JSON.parse(fs.readFileSync('entry/src/main/resources/base/element/string.json', 'utf8')).string;
  const unknown = base.find(item => item.name === 'jw_diag_unknown_empty');
  assert.ok(unknown.value.includes('%1$s') && unknown.value.includes('%2$s'),
    'jw_diag_unknown_empty lost its second placeholder');
});

test('harmony call sites route zero-course captures through the diagnosis mapper', () => {
  const page = fs.readFileSync('entry/src/main/ets/pages/imports/JwImportPage.ets', 'utf8');
  assert.ok(page.includes('JwDiagMapper.map('), 'diagnosis mapper is not wired');
  assert.ok(page.includes('JwParseDiagnostics.classify('), 'classify is never called');
  assert.ok(page.includes("jwViewModel.lastDiagAttempts"), 'Android passes lastDiagAttempts');
  assert.ok(page.includes('jw_err_empty_semester'), 'classify failure fallback missing');
  assert.ok(page.includes('thu:skipped-unsupported='), 'THU skipped extraction missing');
  const marker = page.indexOf('if (courses.length === 0)');
  // kt:1170-1185 — 0 课分支先改判 EMPTY_SEMESTER 快照 (供导出按钮), 再走诊断文案;
  // 窗口放宽到 1400 覆盖快照改判 + diagnoseEmptyCapture 调用。
  const segment = page.slice(marker, marker + 1400);
  assert.ok(segment.includes('diagnoseEmptyCapture'), 'zero-course branch does not diagnose');
  assert.ok(segment.includes('FrameCaptureStatus.EMPTY_SEMESTER'), 'zero-course branch must restamp the dump snapshot');
  // getStringSync 格式化必须走 resId 重载 ($r(...).id, args) — Resource 重载在 Previewer 实测吞参
  assert.ok(page.includes("r('app.string.jw_parse_failed').id, detail") &&
    page.includes("r('app.string.jw_parse_failed_hint')"), 'Android failure message + hint lost');
});

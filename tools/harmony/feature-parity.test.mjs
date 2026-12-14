import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import crypto from 'node:crypto';
import zlib from 'node:zlib';
import ts from 'typescript';
import { execFileSync } from 'node:child_process';

const androidRoot = '/Users/lingion_k/sleepy';
const baseline = process.env.SLEEPY_ANDROID_REVISION || execFileSync('git', ['-C', androidRoot, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();
const androidSource = relative => execFileSync('git', ['-C', androidRoot, 'show', `${baseline}:${relative}`], { encoding: 'utf8' });
const source = relative => fs.readFileSync(`entry/src/main/ets/${relative}`, 'utf8');
function load(relative, imports = {}) {
  const javascript = ts.transpileModule(source(relative), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const exports = {};
  vm.runInNewContext(javascript, {
    exports, require: name => {
      assert.ok(name in imports, `Unexpected runtime dependency ${name}`);
      return imports[name];
    }, Uint8Array, ArrayBuffer, console, TextEncoder, TextDecoder
  });
  return exports;
}

const statuses = { OK: 0, STREAM_END: 1 };
const zipAdapter = {
  ReturnStatus: statuses,
  CompressLevel: { COMPRESS_LEVEL_BEST_COMPRESSION: 9 },
  CompressMethod: { DEFLATED: 8 }, MemLevel: { MEM_LEVEL_DEFAULT: 8 },
  CompressStrategy: { COMPRESS_STRATEGY_DEFAULT_STRATEGY: 0 },
  CompressFlushMode: { FINISH: 4, NO_FLUSH: 0 },
  async createZip() {
    let output;
    let offset = 0;
    const transfer = (stream, compress) => {
      output ??= compress ? zlib.deflateRawSync(Buffer.from(stream.nextIn), { level: 9 })
        : zlib.inflateRawSync(Buffer.from(stream.nextIn));
      const chunk = output.subarray(offset, offset + stream.availableOut);
      new Uint8Array(stream.nextOut).set(chunk);
      stream.availableOut -= chunk.length;
      offset += chunk.length;
      return offset === output.length ? statuses.STREAM_END : statuses.OK;
    };
    return {
      async getZStream() { return {}; },
      async deflateInit2(stream, level, method, window) { assert.equal(window, -15); return 0; },
      async inflateInit2(stream, window) { assert.equal(window, -15); return 0; },
      async deflate(stream) { return transfer(stream, true); },
      async inflate(stream) { return transfer(stream, false); },
      async deflateEnd() {}, async inflateEnd() {}
    };
  }
};
const cryptoAdapter = {
  CryptoMode: { ENCRYPT_MODE: 1, DECRYPT_MODE: 2 },
  createRandom() { return { generateRandomSync: length => ({ data: crypto.randomBytes(length) }) }; },
  createSymKeyGenerator() { return { async convertKey(key) { return key.data; } }; },
  createCipher() {
    let cipher;
    let encrypt;
    return {
      async init(mode, key, params) {
        encrypt = mode === 1;
        cipher = encrypt ? crypto.createCipheriv('aes-128-gcm', key, params.iv.data)
          : crypto.createDecipheriv('aes-128-gcm', key, params.iv.data);
        cipher.setAAD(params.aad.data);
        if (!encrypt) cipher.setAuthTag(params.authTag.data);
      },
      async update(blob) { return { data: cipher.update(blob.data) }; },
      async doFinal() { const final = cipher.final(); return { data: encrypt ? Buffer.concat([final, cipher.getAuthTag()]) : final }; }
    };
  }
};
const codec = load('parser/SleepyShareLinkCodec.ets', {
  '@kit.CryptoArchitectureKit': { cryptoFramework: cryptoAdapter },
  '@kit.BasicServicesKit': { zlib: zipAdapter },
  '@kit.ArkTS': { util: {
    Base64Helper: class {
      encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); }
      decodeSync(text) { return Buffer.from(text, 'base64'); }
    },
    TextEncoder: class { encodeInto(text) { return new TextEncoder().encode(text); } },
    TextDecoder: { create() { return { decodeToString: bytes => new TextDecoder().decode(bytes) }; } }
  } },
  './SleepyNativeExporter': {}
});
const androidTest = androidSource('app/src/test/java/com/lingion/sleepy/data/parser/SleepyShareLinkCodecTest.kt');
const bodyBlock = androidTest.match(/private val goldenBody = listOf\(([\s\S]*?)\)\.joinToString/)[1];
const goldenBody = [...bodyBlock.matchAll(/"([^"\n]*)"/g)].map(match => match[1]).join('\n');
const goldenToken = androidTest.match(/private val webGoldenToken\s*=\s*"([^"]+)"/)[1];
assert.equal(await codec.decodeToken(goldenToken), goldenBody);
const nonce = Uint8Array.from({ length: 12 }, (_, index) => index);
const token = await codec.encodeToken(goldenBody, nonce);
assert.equal(await codec.decodeToken(token), goldenBody);
assert.notEqual(await codec.encodeToken(goldenBody), await codec.encodeToken(goldenBody));
for (const prefix of ['https://sleepy.is-my.app/preview/#share=', 'https://sleepy.is-my.app/preview#share=', '#/share=']) {
  assert.equal(codec.extractToken(`${prefix}abc_123-XYZ`), 'abc_123-XYZ');
}
assert.equal(codec.extractToken('https://sleepy.is-my.app/preview/#/课表'), null);
const corrupted = Buffer.from(token, 'base64url');
corrupted[20] ^= 1;
await assert.rejects(codec.decodeToken(corrupted.toString('base64url')));
await assert.rejects(codec.encodeToken('invalid'));
await assert.rejects(codec.decodeToken(''));
await assert.rejects(codec.decodeToken('AQAB'));
const huge = await codec.encodeToken('#sleepy-v1\n' + 'a'.repeat(524288), nonce);
await assert.rejects(codec.decodeToken(huge), /Decompressed payload exceeds safety limit/);

const responses = [];
const requests = [];
const webdav = load('pages/BackupWebDavClient.ets', { '@kit.RemoteCommunicationKit': { rcp: {
  Request: class { constructor(url, method, headers, body) { Object.assign(this, { url, method, headers, body }); } },
  createSession() { return { async fetch(request) { requests.push(request); return responses.shift(); } }; }
} } });
const dav = new webdav.BackupWebDavClient();
const config = new webdav.WebDavConfig('https://example.com/dav', 'Sleepy', 'user');
const response = (statusCode, text = '') => ({ statusCode, body: new TextEncoder().encode(text).buffer });
const collection = '<d:multistatus xmlns:d="DAV:"><d:response><d:href>/dav/Sleepy</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response></d:multistatus>';
responses.push(response(404), response(201), response(207, '<d:multistatus xmlns:d="DAV:"/>'));
await assert.rejects(dav.testConnection(config, 'password'), error => error.kind === webdav.WebDavFailureKind.INVALID_RESPONSE);
responses.push(response(404), response(201), response(207, collection));
await dav.testConnection(config, 'password');
assert.equal(requests.at(-1).method, 'PROPFIND');
assert.equal(requests.at(-1).headers.Depth, '0');
responses.push(response(207, ' '.repeat(2 * 1024 * 1024 + 1)));
await assert.rejects(dav.listBackups(config, 'password'), error => error.kind === webdav.WebDavFailureKind.INVALID_RESPONSE);
responses.push(response(401));
await assert.rejects(dav.listBackups(config, 'password'), error => error.kind === webdav.WebDavFailureKind.AUTHENTICATION);
await assert.rejects(dav.listBackups(new webdav.WebDavConfig('http://example.com', 'Sleepy', ''), ''), error => error.kind === webdav.WebDavFailureKind.HTTPS_REQUIRED);

const importSheet = source('components/ImportSheet.ets');
const previewMethod = importSheet.slice(importSheet.indexOf('async buildPreview('), importSheet.indexOf('private async acceptPreview('));
assert.match(previewMethod, /WakeUpShareClient\.looksLikeShareCode\(text\)/);
assert.match(previewMethod, /await WakeUpShareClient\.fetchScheduleJson\(text\)/);
assert.match(previewMethod, /parseSchedule\(payload, this\.targetTableId/);
assert.match(previewMethod, /app\.string\.import_failed/);
assert.doesNotMatch(source('pages/imports/ExternalImportPage.ets'), /fetchScheduleJson/);
for (const suffix of ['.html', '.htm', '.xml']) assert.ok(importSheet.includes(`'${suffix}'`));
assert.match(importSheet, /backupOriginalToggle: boolean = true/);
assert.match(importSheet, /appendConflictsToggle: boolean = false/);
const grouping = load('utils/ImportSelectionGroup.ets');
const rows = [
  { groupId: ' ', courseName: ' Math ', teacher: ' A ', room: ' R1 ' },
  { groupId: '', courseName: 'Math', teacher: 'A', room: 'R1' },
  { groupId: 'english', courseName: 'english', teacher: 'B', room: 'R2' }
];
assert.equal(grouping.importCourseGroupKey(rows[0]), 'name:Math|A');
assert.equal(grouping.groupCoursesForImportSelection(rows).length, 2);
assert.equal(grouping.groupCoursesForImportSelection(rows)[0].id, 'name:Math|A');
assert.equal(grouping.filterCoursesBySelectedKeys(rows, ['name:Math|A']).length, 2);

const routeSource = androidSource('app/src/main/java/com/lingion/sleepy/ui/nav/SleepyNavHost.kt');
const androidRoutes = [...routeSource.matchAll(/entry<SleepyRoute\.([A-Za-z]+)>/g)].map(match => match[1]);
const licenseAliases = ['License'];
const expectedPages = androidRoutes.filter(route => !licenseAliases.includes(route)).map(route => route);
const pagesManifest = JSON.parse(fs.readFileSync('entry/src/main/resources/base/profile/main_pages.json', 'utf8'));
const mainPageFiles = pagesManifest.src.map(page => page.replace(/^pages\//, '').replace(/Page$/, ''));
const routeAliases = {
  AddCourseEntry: 'AddCourse',
  AddTable: 'imports/AddTable',
  CreateTable: 'EditTable',
  General: 'GeneralSettings',
  Holiday: 'HolidaySettings',
  TableHoliday: 'HolidaySettings',
  CreatePeriodTable: 'PeriodTableEdit',
  PeriodEdit: 'PeriodTableEdit',
  ScheduleDisplay: 'ScheduleDisplay',
};
assert.equal(androidRoutes.length, 27);
assert.equal(pagesManifest.src.length, 26);
for (const route of expectedPages) {
  const page = routeAliases[route] ?? route;
  const exists = mainPageFiles.includes(page) || fs.existsSync(`entry/src/main/ets/pages/${page}.ets`);
  assert.ok(exists, `missing route page: ${route} -> ${page}`);
}
const localeDirs = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
const releaseNames = [];
for (const locale of localeDirs) {
  const file = `entry/src/main/resources/${locale}/element/string.json`;
  const names = JSON.parse(fs.readFileSync(file, 'utf8')).string.map(item => item.name);
  const duplicates = names.filter((name, index) => names.indexOf(name) !== index);
  assert.deepEqual(duplicates, [], `duplicate resource names in ${locale}`);
  releaseNames.push(names.sort());
}
const baseOnly = new Set(['EntryAbility_desc', 'EntryAbility_label', 'module_desc', 'calendar_permission_reason', 'location_permission_reason']);
const unusedNames = new Set([
  'about_feedback_email', 'about_feedback_github', 'about_qq_copy_action',
  'appearance_header_show_x', 'calendar_alarm_mark', 'calendar_import_loading',
  'calendar_permission_action', 'calendar_permission_explanation', 'calendar_result_summary',
  'calendar_transfer_mark', 'change_group_color', 'color', 'color_auto', 'color_custom',
  'color_follow_group', 'color_group_auto', 'color_refresh', 'color_toast_last_group',
  'color_use_different', 'conflict_default_top_title', 'course_node_range',
  'group_color_confirm_msg', 'group_color_confirm_title', 'jw_fetch_empty',
  'jw_fetch_network', 'jw_fetch_parse_failed', 'jw_fetch_session_expired', 'note', 'room',
  'settings_grid_long_break_spacing_sub', 'short_node_range', 'teacher',
  'today_nav_today_short', 'update_from_jw',
]);
const filteredNames = releaseNames.map(names => names.filter(name => !baseOnly.has(name) && !unusedNames.has(name)));
for (const names of filteredNames.slice(1)) assert.deepEqual(names, filteredNames[0]);
const packageConfig = JSON.parse(fs.readFileSync('AppScope/app.json5', 'utf8').replace(/^\s*\/\/.*$/gm, ''));
assert.equal(packageConfig.app.bundleName, 'com.lingion.sleepy');
{
  const sourceConfigPath = '/Users/lingion_k/Downloads/agconnect-services.json';
  const builtConfigPath = 'entry/src/main/resources/rawfile/agconnect-services.json';
  assert.ok(fs.existsSync(sourceConfigPath), 'missing Downloads agconnect-services.json');
  assert.ok(fs.existsSync(builtConfigPath), 'missing rawfile agconnect-services.json');
  const sourceConfigBytes = fs.readFileSync(sourceConfigPath);
  const builtConfigBytes = fs.readFileSync(builtConfigPath);
  assert.ok(
    sourceConfigBytes.equals(builtConfigBytes),
    'rawfile agconnect-services.json differs from Downloads source'
  );
  const config = JSON.parse(fs.readFileSync(builtConfigPath, 'utf8'));
  assert.equal(config.client.package_name, packageConfig.app.bundleName);
  assert.equal(config.app_info.package_name, packageConfig.app.bundleName);
  assert.equal(config.app_info.app_id, config.client.app_id);
  assert.equal(config.oauth_client.client_id, config.app_info.app_id);
  assert.ok(config.client.api_key, 'missing client.api_key');
  assert.ok(config.client.client_secret, 'missing client.client_secret');
  assert.ok(config.client.project_id, 'missing project_id');
  assert.ok(config.configuration_version, 'missing configuration_version');
}
console.log('PASS: Android golden codec, tamper/size boundaries, WebDAV verification/errors, import wiring and selection grouping');

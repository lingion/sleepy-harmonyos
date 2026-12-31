// 分享、导入导出、备份、日历导入的真机可用性契约。
// 能执行的纯逻辑直接执行 .ets 源码, 原生接口用按 SDK 声明行为编写的替身;
// 只能在界面里体现的约束用源码结构断言。
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import nodeCrypto from 'node:crypto';
import nodeZlib from 'node:zlib';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = 'entry/src/main/ets/';
const read = (p) => fs.readFileSync(path.join(ROOT, ETS, p), 'utf8');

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
      // utils 目录内部以 ./AppPrefs 引用同一模块
      if (specifier === './AppPrefs' && nativeStubs['../utils/AppPrefs']) return nativeStubs['../utils/AppPrefs'];
      assert.ok(specifier.startsWith('.'), `Native dependency without stub: ${specifier} (from ${filename})`);
      return load(path.resolve(path.dirname(filename), specifier));
    };
    vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
      requireLocal, module, module.exports);
    return module.exports;
  }
  return (relative) => load(path.resolve(ROOT, ETS, relative));
}

// ───────────── 一、纯 ArkTS raw DEFLATE ─────────────

function sampleBodies() {
  const courses = Array.from({ length: 300 }, (_, i) =>
    `高等数学${i % 17}|张老师${i % 9}|教学楼${i % 23}-${100 + i}|${i % 7 + 1}|${i % 11 + 1}-${i % 11 + 2}|1-16`).join('\n');
  return {
    empty: Buffer.alloc(0),
    single: Buffer.from('a'),
    twoBytes: Buffer.from('ab'),
    run: Buffer.alloc(100000, 0x61),
    timetable: Buffer.from(`#sleepy-v1\n${courses}`),
    random: nodeCrypto.randomBytes(70000),
    base64: Buffer.from(nodeCrypto.randomBytes(9000).toString('base64')),
    allBytes: Buffer.from(Array.from({ length: 4096 }, (_, i) => i & 0xff)),
    // 斐波那契频次会让未限长的哈夫曼树超过 15 位
    skewed: Buffer.concat(Array.from({ length: 24 }, (_, i) => {
      let a = 1, b = 1;
      for (let k = 0; k < i; k++) [a, b] = [b, a + b];
      return Buffer.alloc(Math.min(a, 60000), 40 + i);
    })),
  };
}

test('deflateRaw 的产出能被标准 zlib 解开, 课表正文压缩率接近最高档', () => {
  const zip = makeLoader({})('utils/MigrationZip');
  for (const [name, body] of Object.entries(sampleBodies())) {
    const packed = zip.deflateRaw(new Uint8Array(body));
    assert.ok(nodeZlib.inflateRawSync(Buffer.from(packed)).equals(body), name);
    const best = nodeZlib.deflateRawSync(body, { level: 9 }).length;
    assert.ok(packed.length <= best * 1.05 + 64, `${name}: ${packed.length} 对比 ${best}`);
  }
});

test('inflateRawBounded 能解开标准 zlib 各种块类型, 并在超过上限时报错', () => {
  const zip = makeLoader({})('utils/MigrationZip');
  const { Z_FIXED, Z_DEFAULT_STRATEGY } = nodeZlib.constants;
  for (const [name, body] of Object.entries(sampleBodies())) {
    for (const options of [{ level: 0 }, { level: 9 }, { level: 9, strategy: Z_FIXED }, { level: 1, strategy: Z_DEFAULT_STRATEGY }]) {
      const out = zip.inflateRawBounded(new Uint8Array(nodeZlib.deflateRawSync(body, options)), 524288);
      assert.ok(Buffer.from(out).equals(body), `${name} ${JSON.stringify(options)}`);
    }
  }
  const exact = nodeZlib.deflateRawSync(Buffer.alloc(1000, 1));
  assert.equal(zip.inflateRawBounded(new Uint8Array(exact), 1000).length, 1000);
  assert.throws(() => zip.inflateRawBounded(new Uint8Array(exact), 999), /exceeds/);
});

test('压缩与解压只读视图自身的字节, 不受底层缓冲偏移影响', () => {
  const zip = makeLoader({})('utils/MigrationZip');
  const host = new Uint8Array(64).fill(0x7a);
  host.set(Buffer.from('sleepy sleepy sleepy'), 9);
  const packed = zip.deflateRaw(host.subarray(9, 29));
  assert.equal(nodeZlib.inflateRawSync(Buffer.from(packed)).toString(), 'sleepy sleepy sleepy');
});

// ───────────── 二、分享链接整条往返 ─────────────

const KEY = nodeCrypto.createHash('sha256').update('sleepy-web-share-v1-key').digest().subarray(0, 16);

// updateReturnsAll 为 false 时模拟驱动把密文留到 doFinal 与标签一起吐出
function makeCrypto(updateReturnsAll) {
  return {
    CryptoMode: { ENCRYPT_MODE: 0, DECRYPT_MODE: 1 },
    createRandom: () => ({ generateRandomSync: (n) => ({ data: new Uint8Array(nodeCrypto.randomBytes(n)) }) }),
    createSymKeyGenerator: () => ({ convertKey: async (b) => ({ raw: Uint8Array.from(b.data) }) }),
    createCipher: () => {
      let engine, encrypting, held = Buffer.alloc(0);
      return {
        async init(mode, key, params) {
          assert.equal(params.algName, 'GcmParamsSpec');
          encrypting = mode === 0;
          engine = encrypting ? nodeCrypto.createCipheriv('aes-128-gcm', key.raw, params.iv.data)
            : nodeCrypto.createDecipheriv('aes-128-gcm', key.raw, params.iv.data);
          engine.setAAD(params.aad.data);
          if (!encrypting) engine.setAuthTag(params.authTag.data);
        },
        async update(blob) {
          const out = engine.update(blob.data);
          if (updateReturnsAll) return { data: new Uint8Array(out) };
          held = out;
          return null;
        },
        async doFinal() {
          const tail = Buffer.concat([held, engine.final()]);
          if (encrypting) return { data: new Uint8Array(Buffer.concat([tail, engine.getAuthTag()])) };
          return tail.length > 0 ? { data: new Uint8Array(tail) } : null;
        }
      };
    }
  };
}

function loadCodec(updateReturnsAll = true) {
  return makeLoader({
    '@kit.CryptoArchitectureKit': { cryptoFramework: makeCrypto(updateReturnsAll) },
    '@kit.ArkTS': { util: {
      Base64Helper: class {
        encodeToStringSync(b) { return Buffer.from(b).toString('base64'); }
        decodeSync(t) { return new Uint8Array(Buffer.from(t, 'base64')); }
      }
    } },
    '../model/ScheduleData': {},
    './SleepyNativeExporter': { exportRawBody: () => '#sleepy-v1\n' }
  })('parser/SleepyShareLinkCodec');
}

test('分享链接编码不依赖系统压缩接口, 线缆协议可由独立实现解开', async () => {
  const body = sampleBodies().timetable.toString('utf8') + '\n名称: 😀 表情';
  for (const mode of [true, false]) {
    const codec = loadCodec(mode);
    const link = await codec.encodeLink(body);
    assert.ok(link.startsWith('https://sleepy.is-my.app/preview/#share='));
    const token = codec.extractToken(link);
    assert.match(token, /^[A-Za-z0-9_-]+$/);
    const envelope = Buffer.from(token, 'base64url');
    assert.equal(envelope[0], 1);
    const d = nodeCrypto.createDecipheriv('aes-128-gcm', KEY, envelope.subarray(1, 13));
    d.setAAD(Buffer.from('sleepy-share-v1'));
    d.setAuthTag(envelope.subarray(-16));
    const packed = Buffer.concat([d.update(envelope.subarray(13, -16)), d.final()]);
    assert.equal(nodeZlib.inflateRawSync(packed).toString('utf8'), body);
    assert.equal(await codec.decodeToken(token), body);
  }
});

test('标准实现生成的令牌能解码, 压缩后与解压后的上限都生效', async () => {
  const codec = loadCodec();
  const seal = (body) => {
    const iv = nodeCrypto.randomBytes(12);
    const c = nodeCrypto.createCipheriv('aes-128-gcm', KEY, iv);
    c.setAAD(Buffer.from('sleepy-share-v1'));
    const sealed = Buffer.concat([c.update(nodeZlib.deflateRawSync(Buffer.from(body), { level: 9 })), c.final()]);
    return Buffer.concat([Buffer.from([1]), iv, sealed, c.getAuthTag()]).toString('base64url');
  };
  assert.equal(await codec.decodeToken(seal('#sleepy-v1\n课表')), '#sleepy-v1\n课表');
  await assert.rejects(codec.decodeToken(seal('#sleepy-v1\n' + 'a'.repeat(524288))), /exceeds safety limit/);
  await assert.rejects(codec.encodeToken('#sleepy-v1\n' + nodeCrypto.randomBytes(70000).toString('base64')),
    (error) => error.message === codec.SHARE_LINK_TOO_LARGE && /exceeds share link limit/.test(error.message));
});

// ── 导出页与分享弹窗 ────────────────────────────────────────────────

const LOCALES = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
const strings = (locale) => new Map(JSON.parse(fs.readFileSync(
  path.join(ROOT, 'entry/src/main/resources', locale, 'element/string.json'), 'utf8')).string
  .map((item) => [item.name, item.value]));

/** 从签名处起按大括号配平取出方法体 */
function body(source, signature) {
  const start = source.indexOf(signature);
  assert.ok(start >= 0, `缺少 ${signature}`);
  let i = source.indexOf('{', source.indexOf(')', start));
  let depth = 0;
  for (let k = i; k < source.length; k++) {
    if (source[k] === '{') depth++;
    if (source[k] === '}' && --depth === 0) return source.slice(start, k + 1);
  }
  throw new Error(`${signature} 大括号不配平`);
}

test('生成链接失败与写剪贴板失败使用不同提示, 六种语言齐全', () => {
  for (const locale of LOCALES) {
    const map = strings(locale);
    assert.ok(map.get('share_link_generate_failed'), `${locale} 缺少 share_link_generate_failed`);
    assert.notEqual(map.get('share_link_generate_failed'), map.get('pg_copy_failed'));
    assert.notEqual(map.get('share_link_generate_failed'), map.get('cmp_copy_failed'));
  }
  for (const [file, signature, failure] of [
    ['pages/ExportPage.ets', 'private async doShareWebLink()', /share_link_generate_failed/],
    ['components/ShareScheduleSheet.ets', 'private async shareWebLink()', /exportFailed/]]) {
    const method = body(read(file), signature);
    assert.match(method, failure, file);
    assert.doesNotMatch(method, /copy_failed/, file);
  }
});

function loadTransferFile(limitPerCall) {
  const files = new Map();
  const state = { opened: 0, closed: 0, failWrite: false };
  const fileIo = {
    OpenMode: { READ_ONLY: 0, READ_WRITE: 2, CREATE: 64, TRUNC: 512 },
    openSync: (uri, mode) => {
      state.opened++;
      if (mode & 512) files.set(uri, Buffer.alloc(0));
      return { fd: { uri, pos: 0 } };
    },
    writeSync: (fd, buffer) => {
      if (state.failWrite) return 0;
      const part = Buffer.from(buffer).subarray(0, limitPerCall);
      files.set(fd.uri, Buffer.concat([files.get(fd.uri), part]));
      return part.length;
    },
    readSync: (fd, buffer) => {
      const part = files.get(fd.uri).subarray(fd.pos, fd.pos + Math.min(limitPerCall, buffer.byteLength));
      new Uint8Array(buffer).set(part);
      fd.pos += part.length;
      return part.length;
    },
    fsyncSync: () => {},
    closeSync: () => { state.closed++; },
  };
  const load = makeLoader({ '@kit.CoreFileKit': { fileIo } });
  return { api: load('parser/TransferFile.ets'), files, state };
}

test('文件读写在系统只处理部分字节时仍然完整, 出错也关闭句柄', () => {
  const { api, files, state } = loadTransferFile(7);
  const text = '高等数学 🎓\n'.repeat(50);
  api.writeTextToUri('u', text);
  assert.equal(files.get('u').toString('utf8'), text);
  assert.equal(Buffer.from(api.readBytesFromUri('u', 1 << 20)).toString('utf8'), text);
  assert.throws(() => api.readBytesFromUri('u', 10), /exceeds/);
  state.failWrite = true;
  assert.throws(() => api.writeTextToUri('u', text), /Unable to write/);
  assert.equal(state.opened, state.closed);
});

test('导出文件名去掉分隔符、保留字符与控制字符', () => {
  const { api } = loadTransferFile(7);
  assert.equal(api.safeExportFileName(' 大一/上\\:*?"<>|\n\t '), '大一上');
  assert.equal(api.safeExportFileName('///'), 'sleepy');
  for (const file of ['pages/ExportPage.ets', 'components/ShareScheduleSheet.ets']) {
    assert.doesNotMatch(read(file), /sleepy_\$\{(this\.tableName\(\)|table\.name)\}/, file);
    assert.doesNotMatch(read(file), /fileIo\.(openSync|writeSync)/, file);
  }
});

test('页内弹窗的卡片自己接住点击, 不把点空白的关闭动作穿透进来', () => {
  for (const file of ['pages/ExportPage.ets', 'components/ShareScheduleSheet.ets',
    'components/PeriodTableShareSheet.ets']) {
    const source = read(file);
    assert.doesNotMatch(source, /HitTestMode\.Transparent/, file);
    assert.match(source, /\.onClick\(\(\): void => \{\}\)/, file);
  }
});

test('底部分享弹窗不可见时不画遮罩', () => {
  for (const file of ['components/ShareScheduleSheet.ets', 'components/PeriodTableShareSheet.ets']) {
    const build = body(read(file), 'build()');
    assert.ok(build.indexOf('backgroundColor(sheetScrim(') >= 0 && build.indexOf('backgroundColor(sheetScrim(') < build.indexOf('this.hide()'), file);
    assert.match(build, /visible \? HitTestMode\.Default : HitTestMode\.None/, file);
  }
});

test('导出页读取失败会结束加载态, 导出前确认课程属于当前所选课表', () => {
  const page = read('pages/ExportPage.ets');
  const appear = body(page, 'async aboutToAppear()');
  assert.match(appear.slice(appear.indexOf('catch')), /this\.loaded = true/);
  assert.match(body(page, 'private async loadCourses()'), /tableId !== this\.selectedTableId/);
  for (const name of ['doExportNativeFile', 'doShareNativeText', 'doShareWebLink', 'doExportWakeUpFile',
    'doExportIcsFile', 'launchXiaoaiImport', 'openCalendarImport']) {
    assert.match(body(page, `private async ${name}()`), /await this\.coursesReady\(\)/, name);
  }
  const group = body(page, '@Builder CalendarAssistantsGroup()');
  // 行组件的副标题不是装饰变量, 文案变化只能靠重新挂载
  assert.doesNotMatch(group, /\? \$r\('app\.string\.calendar_import_loading'\)/);
  assert.match(group, /if \(this\.calendarCoursesPending/);
});

test('拉起小爱失败按系统错误码判断未安装; 返回键先关页内弹窗; 系统不再弹权限框时改走设置', () => {
  const page = read('pages/ExportPage.ets');
  const launch = body(page, 'private async launchXiaoaiImport()');
  assert.doesNotMatch(launch, /not found/);
  assert.match(page, /ABILITY_NOT_EXIST: number = 16000001/);
  assert.match(page, /ABILITY_NO_MATCH: number = 16000019/);
  assert.match(launch, /code === ABILITY_NOT_EXIST \|\| code === ABILITY_NO_MATCH/);
  assert.match(body(page, 'onBackPress()'), /this\.showTablePicker = false/);
  assert.match(body(page, 'private async openCalendarImport()'), /await requestCalendarPermissions\(ctx\)/);
  const calendar = body(read('utils/SystemCalendarManager.ets'), 'export async function requestCalendarPermissions(');
  assert.match(calendar, /dialogShownResults/);
  assert.match(calendar, /requestPermissionOnSetting/);
});

// ── WebDAV 与口令存储 ───────────────────────────────────────────────

function loadWebDav(respond) {
  const log = { sessions: [], requests: [], open: 0 };
  const rcp = {
    Request: class {
      constructor(url, method, headers, content) { Object.assign(this, { url, method, headers, content }); }
    },
    createSession: (configuration) => {
      log.open++;
      log.sessions.push(configuration);
      return {
        fetch: async (request) => { log.requests.push(request); return respond(request); },
        close: () => { log.open--; },
      };
    },
  };
  const api = makeLoader({ '@kit.RemoteCommunicationKit': { rcp } })('pages/BackupWebDavClient.ets');
  return { api, log };
}
const xmlBody = (text) => new Uint8Array(Buffer.from(text)).buffer;

test('WebDAV 每次请求都关闭会话, 超时与不跟随重定向和安卓一致', async () => {
  let fail = false;
  const { api, log } = loadWebDav(() => {
    if (fail) throw new Error('offline');
    return { statusCode: 201, headers: {} };
  });
  const client = new api.BackupWebDavClient();
  const config = new api.WebDavConfig('https://dav.example.com/root', 'Sleepy', 'user');
  await client.upload(config, 'p', 'a.sleepybackup', new Uint8Array([1, 2]));
  fail = true;
  await assert.rejects(client.upload(config, 'p', 'a.sleepybackup', new Uint8Array([1])),
    (e) => e.kind === api.WebDavFailureKind.NETWORK);
  await assert.rejects(client.listBackups(config, 'p'), (e) => e.kind === api.WebDavFailureKind.NETWORK);
  assert.equal(log.open, 0, '会话必须全部关闭');
  for (const session of log.sessions) {
    const transfer = session.requestConfiguration.transfer;
    assert.equal(transfer.autoRedirect, false);
    assert.deepEqual(transfer.timeout, { connectMs: 15000, inactivityMs: 30000, transferMs: 45000 });
  }
});

test('WebDAV 目录与文件匹配不受百分号编码大小写、默认端口、主机大小写和实体影响', async () => {
  const response = (href, inner) => `<D:response><D:href>${href}</D:href><D:propstat><D:prop>${inner}</D:prop></D:propstat></D:response>`;
  const xml = `<?xml version="1.0"?><D:multistatus xmlns:D="DAV:">${
    response('https://DAV.example.com:443/a%26b/%e8%af%be%E8%A1%A8/', '<D:resourcetype><D:collection/></D:resourcetype>')}${
    response('/a&amp;b/%e8%af%be%e8%a1%a8/x.sleepybackup', '<D:resourcetype/><D:getcontentlength>12</D:getcontentlength>')}</D:multistatus>`;
  const { api, log } = loadWebDav(() => ({ statusCode: 207, headers: {}, body: xmlBody(xml) }));
  const client = new api.BackupWebDavClient();
  const config = new api.WebDavConfig('https://dav.example.com/a&b/', '课表', 'user');
  await client.testConnection(config, 'p');
  const list = await client.listBackups(config, 'p');
  assert.deepEqual(list.map((x) => [x.fileName, x.sizeBytes]), [['x.sleepybackup', 12]]);
  assert.equal(log.requests[0].url, 'https://dav.example.com/a&b/%E8%AF%BE%E8%A1%A8');
});

/** 按系统密钥服务的真实约束做替身: 参数必须在初始化时给全, 密文与标签由结束会话返回 */
function loadCredentialStore() {
  const Tag = { ALGORITHM: 1, PURPOSE: 2, KEY_SIZE: 3, BLOCK_MODE: 4, PADDING: 5, NONCE: 6, IV: 7, AE_TAG: 8,
    ASSOCIATED_DATA: 9, KEY_STORAGE_FLAG: 10, DIGEST: 11 };
  const keys = new Map();
  const sessions = new Map();
  const state = { flushed: 0, generated: 0 };
  let next = 1;
  const read = (options, tag) => options.properties.find((p) => p.tag === tag)?.value;
  const huks = {
    HuksTag: Object.fromEntries(Object.entries(Tag).map(([k, v]) => [`HUKS_TAG_${k}`, v])),
    HuksKeyAlg: { HUKS_ALG_AES: 20 },
    HuksKeyPurpose: { HUKS_KEY_PURPOSE_ENCRYPT: 1, HUKS_KEY_PURPOSE_DECRYPT: 2 },
    HuksKeySize: { HUKS_AES_KEY_SIZE_256: 256 },
    HuksCipherMode: { HUKS_MODE_GCM: 32 },
    HuksKeyPadding: { HUKS_PADDING_NONE: 0 },
    HuksKeyStorageType: { HUKS_STORAGE_ONLY_USED_IN_HUKS: 2 },
    hasKeyItem: async (alias) => keys.has(alias),
    generateKeyItem: async (alias) => { state.generated++; keys.set(alias, nodeCrypto.randomBytes(32)); },
    deleteKeyItem: async (alias) => { keys.delete(alias); },
    initSession: async (alias, options) => {
      if (!keys.has(alias)) throw Object.assign(new Error('no key'), { code: 12000011 });
      for (const tag of ['ALGORITHM', 'PURPOSE', 'KEY_SIZE', 'BLOCK_MODE', 'PADDING', 'NONCE', 'ASSOCIATED_DATA']) {
        if (read(options, Tag[tag]) === undefined) throw Object.assign(new Error(tag), { code: 12000002 });
      }
      const nonce = read(options, Tag.NONCE);
      const encrypting = read(options, Tag.PURPOSE) === 1;
      const engine = encrypting
        ? nodeCrypto.createCipheriv('aes-256-gcm', keys.get(alias), nonce)
        : nodeCrypto.createDecipheriv('aes-256-gcm', keys.get(alias), nonce);
      engine.setAAD(read(options, Tag.ASSOCIATED_DATA));
      if (!encrypting) engine.setAuthTag(read(options, Tag.AE_TAG));
      sessions.set(next, { engine, encrypting });
      return { handle: next++ };
    },
    finishSession: async (handle, options) => {
      const { engine, encrypting } = sessions.get(handle);
      const parts = [engine.update(options.inData), engine.final()];
      if (encrypting) parts.push(engine.getAuthTag());
      sessions.delete(handle);
      return { errorCode: 0, outData: new Uint8Array(Buffer.concat(parts)) };
    },
    abortSession: async (handle) => { sessions.delete(handle); },
  };
  const disk = new Map();
  const prefs = {
    getSync: (k, d) => disk.has(k) ? disk.get(k) : d,
    putSync: (k, v) => { disk.set(k, v); },
    deleteSync: (k) => { disk.delete(k); },
    clearSync: () => { disk.clear(); },
    flush: async () => { await null; state.flushed++; },
  };
  const util = { Base64Helper: class {
    encodeToStringSync(b) { return Buffer.from(b).toString('base64'); }
    decodeSync(s) { return new Uint8Array(Buffer.from(s, 'base64')); }
  } };
  const cryptoFramework = { createRandom: () => ({
    generateRandomSync: (n) => ({ data: new Uint8Array(nodeCrypto.randomBytes(n)) }) }) };
  const load = makeLoader({
    '@kit.ArkData': { preferences: { getPreferencesSync: () => prefs } }, '@kit.ArkTS': { util },
    '@kit.UniversalKeystoreKit': { huks }, '@kit.CryptoArchitectureKit': { cryptoFramework },
    '@kit.AbilityKit': {}, '@kit.RemoteCommunicationKit': { rcp: {} },
  });
  return { api: load('pages/BackupCredentialStore.ets'), WebDavConfig: load('pages/BackupWebDavClient.ets').WebDavConfig,
    disk, sessions, state, keys };
}

test('WebDAV 口令经密钥服务加密后能原样读回, 密钥丢失时要求重新输入', async () => {
  const { api, WebDavConfig, disk, sessions, state, keys } = loadCredentialStore();
  const store = api.BackupCredentialStore;
  const config = new WebDavConfig('https://dav.example.com', 'Sleepy', 'user');
  const saved = await store.save({}, config, '口令 p@ss🔑');
  assert.equal(saved.password, '口令 p@ss🔑');
  assert.equal(saved.hasStoredPassword, true);
  assert.ok(![...disk.values()].some((v) => String(v).includes('p@ss')), '明文不得落盘');
  assert.equal(state.flushed, 1, '返回前必须写盘完成');
  const firstIv = disk.get('password_iv');
  await store.save({}, config, '第二次');
  assert.equal(state.generated, 1, '已有密钥要复用');
  assert.notEqual(disk.get('password_iv'), firstIv);
  assert.equal((await store.save({}, config, null)).password, '第二次');
  keys.clear();
  const lost = await store.load({});
  assert.equal(lost.passwordNeedsReentry, true);
  assert.equal(sessions.size, 0, '会话不得泄漏');
  await store.clear({});
  assert.equal(await store.load({}), null);
});

// ───────────── 备份恢复: 按课表编号存放的偏好 ─────────────

// 草稿编解码依赖整套解析器, 每个用例重新转译太慢, 只加载一次
let draftModule = null;

function loadBackupArchive({ local = [], failAt = '' } = {}) {
  const state = { tables: [...local], courses: [], periods: [], next: 100, tx: [], batch: [], transfers: new Map(), prefs: new Map(), cancelled: [], deleteArgs: [] };
  const fileOf = (name) => {
    if (!state.prefs.has(name)) state.prefs.set(name, new Map());
    return state.prefs.get(name);
  };
  const db = {
    importDraftDao: { deleteAll: async () => {}, upsert: async (d) => { state.drafts?.push(d); }, getAll: async () => [] },
    async runInTransaction(work) {
      const before = [[...state.tables], [...state.courses], [...state.periods]];
      state.tx.push('begin');
      try { const r = await work(); state.tx.push('commit'); return r; } catch (e) {
        [state.tables, state.courses, state.periods] = before; state.tx.push('rollback'); throw e;
      }
    },
  };
  const clearHolidayTransfers = (_c, id) => {
    state.transfers.delete(id); fileOf('sleepy_prefs').delete(`holiday_transfer_${id}`);
  };
  // 删表与库外数据清理走仓库真实源码, 才能看出它在事务里动了哪些回滚不了的东西
  const repoSource = read('model/ScheduleRepository.ets');
  const realRepo = new Function('UndoManager', 'TableSideData', 'prefsContextOrNull', 'getHolidayTransfers',
    'setHolidayTransfers', 'clearHolidayTransfers', 'CalendarAlarmScheduler',
    'getCurrentTableId', 'setCurrentTableId', 'clearCurrentTableId', ts.transpileModule(
      `class R {${['  async deleteTable(', '  private async deleteAndHandOver(', '  async purgeTableSideData(', '  private async swapTableSideData(']
        .map((signature) => `${method(repoSource, signature)}\n  }`).join('\n')}\n}`,
      { compilerOptions: { target: 'ES2022' } }).outputText + '\nreturn R.prototype;')(
    { attachSideData: () => {} },
    class { constructor(tableId, transfers, alarms) { Object.assign(this, { tableId, transfers, alarms }); } },
    () => ({}), (_c, id) => state.transfers.get(id) ?? [], () => {}, clearHolidayTransfers,
    class { async cancelForTables(ids) { state.cancelled.push(ids); return new Map(); } },
    () => null, () => {}, () => {});
  class ScheduleRepository {
    async getAllTables() { return [...state.tables]; }
    async getAllPeriodTables() { return [...state.periods]; }
    constructor() {
      this.database = db;
      this.tableDao = {
        deleteById: async (id) => { state.tables = state.tables.filter((t) => t.id !== id); },
        getDefault: async () => state.tables.find((t) => t.isDefault) ?? null,
        getAll: async () => [...state.tables],
        setDefault: async (id) => { for (const t of state.tables) t.isDefault = t.id === id; },
      };
    }
    async captureForUndo() {}
    async cancelCalendarAlarms(id) { state.cancelled.push([id]); }
    notifyAllTables() {} notifyTable() {} notifyWidget() {}
    async deleteTable(...args) { state.deleteArgs.push(args); return realRepo.deleteTable.apply(this, args); }
    deleteAndHandOver(id) { return realRepo.deleteAndHandOver.call(this, id); }
    purgeTableSideData(ids) { return realRepo.purgeTableSideData.call(this, ids); }
    swapTableSideData(entries) { return realRepo.swapTableSideData.call(this, entries); }
    async deletePeriodTable(id) { state.periods = state.periods.filter((t) => t.id !== id); }
    async getCourses(id) { return state.courses.filter((c) => c.tableId === id); }
    async insertTable(t) { t.id = state.next++; state.tables.push(t); return t.id; }
    async insertPeriodTable(t) { t.id = state.next++; state.periods.push(t); return t.id; }
    async insertCourses(c) { if (failAt === 'courses') throw new Error('disk full'); state.courses.push(...c); }
  }
  const native = {
    '@kit.ArkData': { preferences: { getPreferencesSync: (_c, o) => {
      const m = fileOf(o.name);
      return { getAllSync: () => Object.fromEntries(m), clearSync: () => m.clear(), putSync: (k, v) => m.set(k, v), flush: async () => {} };
    } } },
    '@kit.AbilityKit': {}, '@kit.ArkTS': { util: {} },
    '../database/SleepyDatabase': { SleepyDatabase: { init: async () => db } },
    '../model/ScheduleRepository': { ScheduleRepository },
    '../model/UndoManager': { UndoManager: { beginBatch: () => state.batch.push('begin'), endBatch: () => state.batch.push('end') } },
    '../model/ScheduleData': { CourseEntity: class { constructor(o) { Object.assign(this, o); } }, TimeTableEntity: class { constructor(o) { Object.assign(this, o); } } },
    '../model/PeriodTableData': { PeriodTableEntity: class { constructor(o) { Object.assign(this, o); } } },
    '../model/ImportDraftData': { ImportDraftEntity: class { constructor(o) { Object.assign(this, o); } } },
    '../utils/HolidayTransferOps': { HolidayTransferOps: { decodeTransfers: (s) => JSON.parse(s) } },
    '../utils/AppPrefs': { KEY_CURRENT_TABLE_ID: 'current_selected_table_id', clearHolidayTransfers, setHolidayTransfers: (_c, id, v) => {
      if (failAt === 'settings') throw new Error('prefs broken');
      state.transfers.set(id, v); fileOf('sleepy_prefs').set(`holiday_transfer_${id}`, JSON.stringify(v));
    } },
  };
  draftModule ??= makeLoader(native)('jw/JwImportDraft.ets');
  const load = makeLoader({ ...native, '../jw/JwImportDraft': draftModule });
  return { api: load('pages/BackupArchive.ets'), codec: load('utils/MigrationPackage.ets'), state, fileOf, ScheduleRepository };
}

const backupContext = { resourceManager: { getStringByNameSync: (k) => k } };
const TRANSFER = '[{"sourceDate":"2026-10-01","targetDate":"2026-10-10","segmentId":"s"}]';

function packTwoTables(codec) {
  return codec.encodeBackupPackage({
    periodTables: [], importDrafts: [],
    timeTables: [{ id: 3, name: '甲', maxWeek: 20 }, { id: 7, name: '乙', maxWeek: 20 }],
    courses: [{ id: 1, tableId: 7, courseName: '高数', day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16 }],
  }, { sleepy_prefs: { current_selected_table_id: 7, holiday_transfer_7: TRANSFER, holiday_transfer_99: TRANSFER, theme_key: 'default' } }, 1).bytes;
}

test('覆盖恢复后当前课表与调休安排跟随新编号, 全部写库在同一事务和同一撤回动作里', async () => {
  const { api, codec, state, fileOf } = loadBackupArchive({ local: [{ id: 5, name: '旧' }] });
  await api.BackupArchive.importFrom(backupContext, packTwoTables(codec), api.BackupImportMode.OVERWRITE);
  const newId = state.tables.find((t) => t.name === '乙').id;
  const prefs = fileOf('sleepy_prefs');
  assert.equal(prefs.get('current_selected_table_id'), newId);
  assert.equal(prefs.get(`holiday_transfer_${newId}`), TRANSFER);
  assert.ok(!prefs.has('holiday_transfer_7') && !prefs.has('holiday_transfer_99'));
  assert.equal(state.transfers.get(newId).length, 1, '进程内缓存要一起更新');
  assert.deepEqual(state.tx, ['begin', 'commit']);
  assert.deepEqual(state.batch, ['begin', 'end']);
});

for (const mode of ['OVERWRITE', 'MERGE']) {
  test(`${mode} 恢复后草稿的目标课表跟随新编号, 包内没有的课表改为新建导入`, async () => {
    const { api, codec, state } = loadBackupArchive({ local: [{ id: 7, name: '本机' }] });
    const stored = [];
    state.drafts = stored;
    const pack = codec.encodeBackupPackage({
      periodTables: [], courses: [], timeTables: [{ id: 7, name: '乙', maxWeek: 20 }],
      importDrafts: [
        { id: 'a', payloadJson: '{"targetTableId":7,"tableName":"甲"}' },
        { id: 'b', payloadJson: '{"targetTableId":99,"tableName":"丙"}' },
      ],
    }, { sleepy_prefs: {} }, 1).bytes;
    await api.BackupArchive.importFrom(backupContext, pack, api.BackupImportMode[mode]);
    const newId = state.tables.find((t) => t.name === '乙').id;
    assert.notEqual(newId, 7);
    assert.deepEqual(stored.map((d) => JSON.parse(d.payloadJson)),
      [{ targetTableId: newId, tableName: '甲' }, { tableName: '丙' }]);
  });
}

test('合并恢复不改本机当前课表, 也不把别人的调休安排写到本机同编号课表', async () => {
  const { api, codec, state, fileOf } = loadBackupArchive({ local: [{ id: 7, name: '本机' }] });
  fileOf('sleepy_prefs').set('current_selected_table_id', 7);
  await api.BackupArchive.importFrom(backupContext, packTwoTables(codec), api.BackupImportMode.MERGE);
  const prefs = fileOf('sleepy_prefs');
  assert.equal(prefs.get('current_selected_table_id'), 7);
  assert.ok(!prefs.has('holiday_transfer_7'));
  assert.equal(prefs.get(`holiday_transfer_${state.tables.find((t) => t.name === '乙').id}`), TRANSFER);
});

test('覆盖恢复中途失败时本机课表仍在', async () => {
  const { api, codec, state } = loadBackupArchive({ local: [{ id: 5, name: '旧' }], failAt: 'courses' });
  await assert.rejects(api.BackupArchive.importFrom(backupContext, packTwoTables(codec), api.BackupImportMode.OVERWRITE), /disk full/);
  assert.deepEqual(state.tables.map((t) => t.name), ['旧']);
  assert.deepEqual(state.batch, ['begin', 'end']);
});

// ───────────── 完整备份: 小组件外观与大尺寸周视图设置 ─────────────

test('导出带上今日小组件外观与大尺寸周视图的节次列位置, 文件名与键名按安卓', async () => {
  const { api, codec, fileOf } = loadBackupArchive();
  fileOf('widget_today_appearance').set('12', 80).set('course_marker_12', true)
    .set('remaining_capsule_12', false).set('bg_color_12', '#FF112233').set('custom_bg_colors', '#FF112233');
  fileOf('widget_instance_prefs').set('widget_wide_grid_label_side_12', 'RIGHT');
  const decoded = codec.decodeBackupPackage(await api.BackupArchive.exportAll(backupContext));
  assert.deepEqual({ ...decoded.prefFiles.widget_today_appearance }, {
    12: 80, course_marker_12: true, remaining_capsule_12: false, bg_color_12: '#FF112233', custom_bg_colors: '#FF112233',
  });
  assert.deepEqual({ ...decoded.prefFiles.widget_wide_grid }, { side_12: 'RIGHT' });
});

test('恢复安卓包时写回小组件外观, 节次列位置换成本机键, 认不出的值不写', async () => {
  const { api, codec, fileOf, state } = loadBackupArchive();
  const bytes = codec.encodeBackupPackage({ periodTables: [], timeTables: [], courses: [], importDrafts: [] }, {
    widget_today_appearance: { 12: 60, course_marker_12: true },
    widget_wide_grid: { side_12: 'RIGHT', side_13: 'UP', side_x: 'LEFT' },
  }, 1).bytes;
  await api.BackupArchive.importFrom(backupContext, bytes, api.BackupImportMode.OVERWRITE);
  assert.equal(fileOf('widget_today_appearance').get('12'), 60);
  assert.equal(fileOf('widget_today_appearance').get('course_marker_12'), true);
  const instance = fileOf('widget_instance_prefs');
  assert.equal(instance.get('widget_wide_grid_label_side_12'), 'RIGHT');
  assert.ok(!instance.has('widget_wide_grid_label_side_13') && !instance.has('widget_wide_grid_label_side_x'));
  assert.ok(!state.prefs.has('widget_wide_grid'), '鸿蒙不读的文件不落盘');
});

test('覆盖恢复的包里没有节次列位置时保留本机的, 有则按包内整体替换', async () => {
  const restore = async (files) => {
    const env = loadBackupArchive();
    env.fileOf('widget_instance_prefs').set('widget_wide_grid_label_side_7', 'RIGHT');
    // 有课表才算覆盖恢复
    const full = env.codec.encodeBackupPackage({ periodTables: [], timeTables: [{ id: 1, name: 'a' }], courses: [],
      importDrafts: [] }, files, 1).bytes;
    await env.api.BackupArchive.importFrom(backupContext, full, env.api.BackupImportMode.OVERWRITE);
    return env.fileOf('widget_instance_prefs');
  };
  assert.equal((await restore({})).get('widget_wide_grid_label_side_7'), 'RIGHT');
  const replaced = await restore({ widget_wide_grid: { side_8: 'LEFT' } });
  assert.ok(!replaced.has('widget_wide_grid_label_side_7'));
  assert.equal(replaced.get('widget_wide_grid_label_side_8'), 'LEFT');
});

test('覆盖恢复的包只带一部分小组件数据时, 没带的显示设置保留本机的, 本机绑定不保留', async () => {
  const { api, codec, fileOf } = loadBackupArchive();
  fileOf('widget_instance_prefs').set('widget_wide_grid_label_side_7', 'RIGHT')
    .set('widget_scroll_enabled_7', false).set('widget_compact_today_first_7', true)
    .set('widget_table_binding_7', 99);
  const bytes = codec.encodeBackupPackage({ periodTables: [], timeTables: [{ id: 1, name: 'a' }], courses: [],
    importDrafts: [] }, { widget_scroll_prefs: { scroll_8: true } }, 1).bytes;
  await api.BackupArchive.importFrom(backupContext, bytes, api.BackupImportMode.OVERWRITE);
  const instance = fileOf('widget_instance_prefs');
  assert.equal(instance.get('widget_scroll_enabled_8'), true);
  assert.ok(!instance.has('widget_scroll_enabled_7'), '包里带了滚动设置就整体替换');
  assert.equal(instance.get('widget_wide_grid_label_side_7'), 'RIGHT');
  assert.equal(instance.get('widget_compact_today_first_7'), true);
  assert.ok(!instance.has('widget_table_binding_7'), '旧课表已删, 绑定不能留');
});

// ───────────── 恢复结果与失败原因 ─────────────

const emptyDb = { periodTables: [], timeTables: [], courses: [], importDrafts: [] };

function withExtraModules(codec, zip, names) {
  const base = zip.zipRead(codec.encodeBackupPackage(emptyDb, {}, 1).bytes);
  return zip.zipStore([...base, ...names.map((name) => new zip.ZipEntry(`modules/${name}.json`, zip.utf8Encode('{}')))], 1);
}

test('认不出的模块按名字排序记进恢复结果, 安卓自己的模块名不算', async () => {
  const { api, codec } = loadBackupArchive();
  const zip = makeLoader({})('utils/MigrationZip.ets');
  const bytes = withExtraModules(codec, zip, ['zeta', 'credentials', 'alpha']);
  const report = await api.BackupArchive.importFrom(backupContext, bytes, api.BackupImportMode.MERGE);
  assert.deepEqual([...report.ignoredModules], ['alpha', 'zeta']);
});

test('读取失败区分不是备份、版本更新与文件损坏', () => {
  const { api, codec } = loadBackupArchive();
  const zip = makeLoader({})('utils/MigrationZip.ets');
  const pack = (entries) => zip.zipStore(entries.map(([n, t]) => new zip.ZipEntry(n, zip.utf8Encode(t))), 1);
  const manifest = (version, format = 'sleepy-migration') => JSON.stringify({ format, version });
  const reason = (bytes) => {
    try {
      api.BackupArchive.parse(bytes, backupContext);
    } catch (e) {
      return e.message;
    }
    return 'ok';
  };
  const good = codec.encodeBackupPackage(emptyDb, {}, 1).bytes;
  const notBackup = 'settings_migration_import_not_backup';
  const damaged = 'settings_migration_import_damaged';
  assert.equal(reason(new Uint8Array(0)), notBackup);
  assert.equal(reason(zip.utf8Encode('hello')), notBackup);
  assert.equal(reason(zip.utf8Encode('{"format":"other"}')), notBackup);
  assert.equal(reason(pack([['readme.txt', 'x']])), notBackup);
  assert.equal(reason(pack([['manifest.json', manifest(1, 'other')]])), notBackup);
  assert.equal(reason(pack([['manifest.json', manifest(2)]])), 'settings_migration_import_newer');
  assert.equal(reason(zip.utf8Encode('{"format":"sleepy-backup","version":2}')), 'settings_migration_import_newer');
  assert.equal(reason(good.subarray(0, good.length - 10)), damaged);
  assert.equal(reason(pack([['manifest.json', '{']])), damaged);
  assert.equal(reason(pack([['manifest.json', manifest(1)], ['modules/database.json', '[']])), damaged);
});

test('恢复成功时在结果下面另起一行列出忽略掉的内容, 没有忽略就不加', async () => {
  const run = async (ignoredModules) => {
    const toasts = [];
    const body = method(read('pages/BackupPage.ets'), 'private async runImport(');
    const Page = new Function('BackupArchive', 'republishRestoredPrefs', 'WidgetUpdater', 'promptAction', 'getContext', '$r',
      ts.transpileModule(`class P {${body}\n  }\n}`, { compilerOptions: { target: 'ES2022' } }).outputText + '\nreturn P;')(
      { importFrom: async () => ({ timeTables: 1, courses: 2, ignoredModules, settingsFailed: false, tablesKept: false }) },
      () => {}, { refreshAll: async () => {} }, { showToast: (o) => toasts.push(o.message) },
      () => ({ resourceManager: { getStringSync: (name, ...args) => `${name}(${args.join('|')})` } }),
      (name) => ({ id: name.replace('app.string.', '') }));
    const page = Object.assign(new Page(), { pendingImportBytes: new Uint8Array([1]), busy: false });
    await page.runImport(0);
    return toasts[0];
  };
  assert.equal(await run([]), 'settings_migration_import_done(1|2)');
  assert.equal(await run(['alpha', 'zeta']),
    'settings_migration_import_done(1|2)\nsettings_migration_import_skipped(alpha, zeta)');
});

test('恢复相关新文案六种语言与安卓一致', () => {
  const root = process.env.SLEEPY_ANDROID_ROOT;
  const pairs = [['base', 'values'], ['en_US', 'values-en'], ['zh_CN', 'values'], ['zh_TW', 'values-zh-rTW'],
    ['es_ES', 'values-es'], ['ja_JP', 'values-ja']];
  for (const [mine, theirs] of pairs) {
    const harmony = new Map(JSON.parse(fs.readFileSync(
      new URL(`../../entry/src/main/resources/${mine}/element/string.json`, import.meta.url))).string.map((v) => [v.name, v.value]));
    const xml = execFileSync('git', ['-C', root, 'show', `github/main:app/src/main/res/${theirs}/strings.xml`],
      { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
    for (const key of ['settings_migration_import_skipped', 'settings_migration_import_not_backup',
      'settings_migration_import_newer', 'settings_migration_import_damaged']) {
      const value = xml.match(new RegExp(`name="${key}"[^>]*>([^<]*)<`))[1].replace(/\\(['"])/g, '$1');
      assert.equal(harmony.get(key), value, `${mine} ${key}`);
    }
  }
});

// ───────────── 备份页 ─────────────

const method = (src, head) => {
  const at = src.indexOf(head);
  assert.ok(at >= 0, `缺少 ${head}`);
  return src.slice(at, src.indexOf('\n  }\n', at));
};

test('隐私政策同意版本是设备自己的状态, 不进备份包, 恢复时也不被清掉或带入', () => {
  const codec = makeLoader({})('utils/MigrationPackage.ets');
  assert.equal(codec.isExcludedPrefKey('privacy_consent_version'), true);
  assert.equal(codec.isExcludedPrefKey('theme_key'), false);
});

test('备份页: 恢复后重新发布偏好, 读写走完整读写函数, 解析失败说明原因', () => {
  const src = read('pages/BackupPage.ets');
  const publish = src.slice(src.indexOf('function republishRestoredPrefs('), src.indexOf('/** 两位补零 */'));
  // 启动时发布的每一项恢复后都要再发布, 避免以后只加一处
  const ability = read('entryability/EntryAbility.ets');
  const names = new Set([...ability.matchAll(/\b(publish\w*Prefs?)\(this\.context\)/g)].map((m) => m[1]));
  assert.ok(names.size >= 7);
  for (const name of names) assert.match(publish, new RegExp(`${name}\\(context\\)`), name);
  assert.match(method(src, 'private async runImport('), /republishRestoredPrefs\(/);
  assert.match(method(src, 'private async exportLocal('), /writeBytesToUri\(/);
  assert.match(method(src, 'private async pickLocalBackup('), /readBytesFromUri\(/);
  assert.doesNotMatch(src, /fileIo\./);
  assert.match(method(src, 'private offerImport('), /BackupArchive\.parse[\s\S]*e\.message/);
  for (const name of ['uploadToWebDav', 'loadRemoteBackups', 'downloadRemoteBackup']) {
    const body = method(src, `private async ${name}(`);
    const guard = body.indexOf('this.busy = true');
    assert.ok(guard > 0 && guard < body.indexOf('BackupCredentialStore.load'), `${name} 先占用再读凭据`);
    assert.ok(body.indexOf('try {') < body.indexOf('BackupCredentialStore.load'), `${name} 凭据读取在 try 内`);
  }
});

test('备份页: 弹窗接住点击且不超高, 按钮可换行, 返回键先关弹窗, 展示的是已保存配置', () => {
  const src = read('pages/BackupPage.ets');
  const dialogs = src.slice(src.indexOf('@Builder ImportConfirmDialog()'), src.indexOf('@Builder WebDavGlassBusySpinner()'));
  assert.equal(dialogs.match(/\.onClick\(\(\): void => \{\}\)/g)?.length, 5);
  assert.equal(dialogs.match(/constraintSize\(\{ maxWidth: [^\n]*maxHeight: '90%' \}\)/g)?.length, 5);
  assert.equal(dialogs.match(/DialogActionButtons\(\{/g)?.length, 5);
  assert.doesNotMatch(dialogs, /Blank\(\)/);
  assert.match(method(src, 'onBackPress(): boolean'), /if \(!this\.busy\) this\.showWebDavSettings = false/);
  assert.match(dialogs, /webdav_upload_confirm_target'\)\.id, this\.savedServerUrl, this\.savedDirectory/);
  assert.match(method(src, 'private openWebDavSettings('), /this\.resetWebDavInputs\(\)/);
  assert.match(method(src, 'private resetWebDavInputs('), /this\.webdavServerUrl = this\.savedServerUrl/);
  assert.match(dialogs, /\.width\(40\)\.height\(40\)\.padding\(8\)/);
  assert.match(src, /ForEach\(\[this\.glassRowsKey\(\)\]/);
});

// ───────────── 外部导入 ─────────────

function loadExternalImport(content, { chunk = 7 } = {}) {
  const pushed = [];
  let offset = 0;
  const fileIo = {
    OpenMode: { READ_ONLY: 0 },
    openSync: (uri) => { if (uri.includes('missing')) throw new Error('No such file'); offset = 0; return { fd: 3 }; },
    // 每次只给出一小段, 与真机读云盘或管道的行为一致
    readSync: (_fd, buf) => {
      const n = Math.min(chunk, buf.byteLength, content.length - offset);
      new Uint8Array(buf).set(content.subarray(offset, offset + n));
      offset += n;
      return n;
    },
    statSync: () => ({ size: content.length }), closeSync: () => {}, readTextSync: () => { throw new Error('No such file'); },
  };
  const api = makeLoader({
    '@kit.AbilityKit': {}, '@kit.CoreFileKit': { fileIo }, '@kit.ArkTS': { util: { TextDecoder } },
    '@kit.ArkUI': { router: { pushUrl: async (o) => pushed.push(o.url) } },
    '@kit.ShareKit': { systemShare: { getSharedData: async (want) => ({ getRecords: () => want.records }) } },
    '../utils/AppPrefs': { prefsContextOrNull: () => null },
  })('entryability/ExternalImport.ets');
  return { api, pushed };
}

test('外部导入: 分段返回的文件读完整, 出错时按当前语言说明原因', async () => {
  const text = '{"课程":"高等数学"}'.repeat(20);
  const { api, pushed } = loadExternalImport(new TextEncoder().encode('\uFEFF' + text));
  const context = { resourceManager: { getStringByNameSync: (k) => `[${k}]` } };
  api.handleExternalImportWant({ action: 'ohos.want.action.viewData', uri: 'file://docs/a.json' });
  await api.openExternalImportPage(context);
  assert.deepEqual(pushed, ['pages/imports/ExternalImportPage']);
  assert.equal(await api.readExternalImportText(api.takePendingExternalImportUri()), text);
  await assert.rejects(api.readExternalImportText('file://missing'), /\[wc_ext_import_unreadable\]/);
  const big = loadExternalImport(new Uint8Array(5 * 1024 * 1024 + 1), { chunk: 1 << 20 });
  await big.api.openExternalImportPage(context);
  await assert.rejects(big.api.readExternalImportText('file://docs/big'), /\[wc_ext_import_too_large\]/);
});

test('外部导入: 新内容顶替旧内容, 不留下另一个槽里的旧文件', async () => {
  const { api } = loadExternalImport(new Uint8Array(0));
  await api.handleExternalImportWant({ action: 'ohos.want.action.viewData', uri: 'file://docs/old.json' });
  await api.handleExternalImportWant({ action: 'ohos.want.action.sendData', records: [{ content: '新文本' }] });
  assert.equal(api.takePendingExternalImportText(), '新文本');
  assert.equal(api.hasPendingExternalImport(), false);
});

// ───────────── 导入面板 ─────────────

test('导入面板: 新建课表成功后关掉预览并通知页面, 复制提示词有成败反馈', () => {
  const s = read('components/ImportSheet.ets');
  const confirm = method(s, 'private async confirmOnConfirm(');
  const done = confirm.slice(confirm.indexOf('await applyNewTableImport('), confirm.indexOf('} catch (e)', confirm.indexOf('await applyNewTableImport(')));
  assert.match(done, /this\.preview = null;[\s\S]*this\.onImported\(\)[\s\S]*import_success/);
  assert.match(method(s, 'private async onAiRowTap('), /catch[\s\S]*cmp_copy_failed/);
  assert.equal((s.match(/this\.copyAiPrompt\(\)/g) ?? []).length, 1, '只有带提示的入口可以调用复制');
});

test('导入面板: 弹窗卡片接住点击, 矮屏限高, 可用状态变化会重建行', () => {
  const s = read('components/ImportSheet.ets');
  assert.doesNotMatch(s, /HitTestMode\.Transparent|Blank\(\)\.height|fileIo\.readTextSync/);
  assert.equal((s.match(/\.onClick\(\(\): void => \{\}\)/g) ?? []).length, 13, '六个弹窗各有两种外观, 导入目标询问框两种外观共用一个');
  assert.match(s, /this\.hostHeight - reserve/);
  assert.match(s, /ForEach\(\[this\.canImport\(\)\]/);
  assert.match(s, /ForEach\(\[`\$\{this\.textExpanded\}-\$\{this\.canImport\(\)\}`\]/);
  assert.doesNotMatch(method(s, '  ConfirmTextContent() {'), /Scroll\(\)/, '外层已滚动, 内层再嵌套会卡住手势');
});

// ───────────── 系统日历写入与删除 (执行型) ─────────────

function makeCalendarHost() {
  const host = { calendars: [], failList: false, failRead: false, failUpdate: false, failDelete: false, nextId: 1 };
  host.addCalendar = (id, type = 'local') => {
    const events = new Map();
    const cal = {
      id, events,
      getAccount: () => ({ name: `acc${id}`, type, displayName: `Cal${id}` }),
      getEvents: async (filter) => {
        if (host.failRead) throw new Error('read failed');
        const all = [...events.values()];
        return filter ? all.filter((e) => filter.ids.includes(e.id)) : all;
      },
      addEvent: async (e) => { const id2 = host.nextId++; events.set(id2, { ...e, id: id2 }); return id2; },
      updateEvent: async (e) => { if (host.failUpdate) throw new Error('update failed'); events.set(e.id, { ...events.get(e.id), ...e }); },
      deleteEvent: async (id2) => { if (host.failDelete) throw new Error('delete failed'); events.delete(id2); }
    };
    host.calendars.push(cal);
    return cal;
  };
  const crypto = { createMd: () => { const h = nodeCrypto.createHash('sha256');
    return { updateSync: (b) => h.update(b.data), digestSync: () => ({ data: new Uint8Array(h.digest()) }) }; } };
  const load = makeLoader({
    '@kit.CalendarKit': { calendarManager: {
      CalendarType: { LOCAL: 'local', EMAIL: 'email', BIRTHDAY: 'birthday', CALDAV: 'caldav', SUBSCRIBED: 'subscribed' },
      EventType: { NORMAL: 0 },
      EventFilter: { filterById: (ids) => ({ ids }) },
      getCalendarManager: () => ({
        getAllCalendars: async () => { if (host.failList) throw new Error('list failed'); return host.calendars; },
        createCalendar: async () => host.addCalendar(99)
      })
    } },
    '@kit.AbilityKit': { abilityAccessCtrl: { GrantStatus: { PERMISSION_GRANTED: 0 }, createAtManager: () => ({ checkAccessTokenSync: () => 0 }) } },
    '@kit.CryptoArchitectureKit': { cryptoFramework: crypto },
    '@kit.BasicServicesKit': { systemDateTime: { getTimezoneSync: () => 'Asia/Shanghai' } },
    '@kit.ArkTS': { util: { TextEncoder: class { encodeInto(t) { return new Uint8Array(Buffer.from(t)); } } } },
    '@ohos.resourceManager': {}, '@ohos.reminderAgentManager': {}, '@kit.ArkData': { preferences: {} },
    '../model/ScheduleData': { CourseEntity: class {}, TimeTableEntity: class {} },
    './AppPrefs': { AppPrefs: {}, getHolidayTransfers: () => [] },
    './TimeTableUtils': { effectiveCourseTime: (custom, s, e) => custom ? [s, e] : ['10:00', '11:40'] },
    '../model/CalendarImportRecordData': { CalendarImportRecordEntity: class {
      constructor(i) { Object.assign(this, { id: 0, eventId: 0, fingerprint: '' }, i); } } },
    './HolidayTransferOps': { HolidayTransferOps: {
      courseDateForDate: (d) => d, coursesForDate: (d, _s, _m, courses) => courses.filter((c) => c.date === d) } },
    './WeekDisplayResolver': {}
  });
  host.api = load('utils/SystemCalendarManager');
  host.mgr = new host.api.SystemCalendarManager({ applicationInfo: { accessTokenId: 1 } });
  const now = new Date();
  host.course = { id: 7, courseName: '高等数学', teacher: '', note: '', room: 'A101', startNode: 1, step: 2,
    startTime: '08:00', endTime: '09:40', isIrregularTime: true, fixedDate: null, date: host.api.formatCalendarDate(now) };
  host.table = { id: 3, startDate: host.api.formatCalendarDate(now), maxWeek: 20, timeJson: '' };
  host.records = [];
  host.run = (minutes = 15) => host.mgr.import(host.table, [host.course],
    new host.api.CalendarImportOptions({ calendarId: host.calendars[0].id, reminderMinutes: minutes }), 'b', [...host.records],
    async (r) => {
      if (r.id > 0 && r.eventId <= 0) { host.records = host.records.filter((x) => x.id !== r.id); return; }
      if (r.id > 0) host.records = host.records.map((x) => x.id === r.id ? r : x);
      else { r.id = host.records.length + 1; host.records.push(r); }
    });
  return host;
}

test('日历导入: 读取事件失败时计入失败, 不清记录也不重复插入', async () => {
  const h = makeCalendarHost();
  const cal = h.addCalendar(1);
  assert.equal((await h.run()).inserted, 1);
  assert.equal((await h.run()).unchanged, 1);
  h.failRead = true;
  const r = await h.run();
  assert.ok(r.errors >= 1);
  assert.equal(h.records.length, 1);
  assert.equal(cal.events.size, 1);
});

test('日历导入: 丢了记录时按标记找回, 找回后更新失败计入失败', async () => {
  const h = makeCalendarHost();
  const cal = h.addCalendar(1);
  await h.run();
  h.records = [];
  h.failUpdate = true;
  assert.equal((await h.run(30)).errors, 1);
  assert.equal(h.records.length, 0);
  h.failUpdate = false;
  assert.equal((await h.run(30)).unchanged, 1);
  assert.equal(cal.events.size, 1);
  assert.equal(h.records.length, 1);
});

test('日历删除: 读不到日历或事件时保留记录, 删除报错单独计数', async () => {
  const h = makeCalendarHost();
  const cal = h.addCalendar(1);
  await h.run();
  const del = () => h.mgr.deleteManagedForTable([...h.records], async (id) => { h.records = h.records.filter((x) => x.id !== id); });
  h.failList = true;
  await assert.rejects(del());
  await assert.rejects(h.mgr.writableCalendars());
  h.failList = false;
  h.failRead = true;
  let r = await del();
  assert.deepEqual([r.missing, r.errors, h.records.length], [0, 1, 1]);
  h.failRead = false; h.failDelete = true;
  r = await del();
  assert.deepEqual([r.skippedEdited, r.errors, h.records.length], [0, 1, 1]);
  h.failDelete = false;
  r = await del();
  assert.deepEqual([r.deleted, r.errors, h.records.length, cal.events.size], [1, 0, 0, 0]);
});

test('日历导入: 只置了自定义时间标记的课程按自定义时间写入', async () => {
  const h = makeCalendarHost();
  const cal = h.addCalendar(1);
  Object.assign(h.course, { isIrregularTime: false, ownTime: true, startTime: '18:00', endTime: '19:30' });
  await h.run();
  const [event] = [...cal.events.values()];
  assert.deepEqual([new Date(event.startTime).getHours(), new Date(event.endTime).getMinutes()], [18, 30]);
});

test('日历重新导入: 课程删除或改期后清掉旧日程, 手动改过的保留', async () => {
  const h = makeCalendarHost();
  const cal = h.addCalendar(1);
  await h.run();
  const [oldId] = [...cal.events.keys()];
  // 改期: 同一课程换了课次日期, 旧课次没有对应的新日程
  h.course.id = 8;
  const moved = await h.run();
  assert.deepEqual([moved.inserted, moved.deleted, cal.events.size, h.records.length], [1, 1, 1, 1]);
  assert.ok(!cal.events.has(oldId));
  const [keptId] = [...cal.events.keys()];
  cal.events.get(keptId).title = '手动改过';
  h.course.id = 9;
  const edited = await h.run();
  assert.deepEqual([edited.deleted, edited.skippedEdited, cal.events.has(keptId)], [0, 1, true]);
});

test('日历列表: 本地日历排在生日与订阅日历之前', async () => {
  const h = makeCalendarHost();
  h.addCalendar(1, 'birthday'); h.addCalendar(2, 'subscribed'); h.addCalendar(3, 'email'); h.addCalendar(4, 'local');
  assert.deepEqual((await h.mgr.writableCalendars()).map((c) => c.id), [4, 3, 1, 2]);
});

test('日历弹窗: 写入期间不可关闭, 返回键先关内层确认框, 失败原因分开提示', () => {
  const s = read('components/CalendarImportDialog.ets');
  const page = read('pages/ExportPage.ets');
  assert.match(method(s, 'private dismiss('), /if \(this\.busy\)/);
  assert.match(method(s, 'private onBackSignal('), /showFinalConfirm[\s\S]*showDeleteConfirm[\s\S]*this\.dismiss\(\)/);
  assert.match(method(page, 'onBackPress('), /calendarBackSignal\+\+/);
  assert.match(page, /backSignal: this\.calendarBackSignal/);
  const doImport = method(s, 'private async doImport(');
  assert.ok(doImport.indexOf('this.busy = true') < doImport.indexOf('await '), '先置忙再等待, 防止重复点击');
  const del = method(s, 'private async deleteManaged(');
  assert.ok(del.indexOf('this.busy = true') < del.indexOf('await '));
  assert.match(del, /outcome\.errors > 0/);
  assert.match(s, /calendar_read_failed/);
  assert.doesNotMatch(s, /HitTestMode\.Transparent/);
  assert.doesNotMatch(s, /Blank\(\)\.height/);
  assert.match(s, /MinutesField\(\$\$: MinutesFieldParams\)/);
});

// ───────────── ICS 导入与夏令时 ─────────────

test('ICS 导入: 学期跨过夏令时切换日时, 截止周次不少算一周', () => {
  const previous = process.env.TZ;
  const ics = (start, until) => ['BEGIN:VCALENDAR', 'BEGIN:VEVENT', 'SUMMARY:高等数学',
    `DTSTART:${start}T080000`, `DTEND:${start}T094000`, `RRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=${until}T235959Z`,
    'DESCRIPTION:第1 - 2节\\n教一101\\n张老师', 'LOCATION:教一101 张老师', 'END:VEVENT', 'END:VCALENDAR'].join('\r\n');
  try {
    for (const zone of ['Asia/Shanghai', 'America/New_York', 'Europe/Madrid']) {
      process.env.TZ = zone;
      const parser = makeLoader({ '@kit.AbilityKit': {}, '../utils/AppPrefs': { prefsContextOrNull: () => null } })('parser/ScheduleParser');
      const result = parser.parseSchedule(ics('20260302', '20260615'), 1, '#FF0000');
      assert.deepEqual(result.courses.map((c) => [c.startWeek, c.endWeek]), [[1, 16]], zone);
    }
  } finally {
    if (previous === undefined) delete process.env.TZ; else process.env.TZ = previous;
  }
});

// ───────────── ICS 隔周课程 ─────────────

const icsStubs = () => ({ '@kit.AbilityKit': {}, '@kit.BasicServicesKit': {}, '../utils/AppPrefs': { prefsContextOrNull: () => null } });
const weekRows = (courses) => courses
  .map((c) => [c.courseName, c.day, c.startWeek, c.endWeek, c.type, c.room])
  .sort((a, b) => JSON.stringify(a).localeCompare(JSON.stringify(b)));

test('ICS 导出再导入: 单周、双周、每周与单次课程的周次类型保持不变', () => {
  const load = makeLoader(icsStubs());
  const { CourseEntity, TimeTableEntity } = load('model/ScheduleData');
  const { exportIcs } = load('parser/ScheduleExporter');
  const { parseSchedule } = load('parser/ScheduleParser');
  const table = new TimeTableEntity({
    id: 1, name: '往返', startDate: '2026-03-02', maxWeek: 20, nodesPerDay: 4,
    timeJson: JSON.stringify([1, 2, 3, 4].map((n) => ({ node: n, start: `0${7 + n}:00`, end: `0${7 + n}:45` })))
  });
  const course = (id, courseName, day, startWeek, endWeek, type, room) => new CourseEntity({
    id, groupId: '', tableId: 1, courseName, teacher: '张老师', room, note: '', day,
    startNode: 1, step: 2, startWeek, endWeek, type, color: '#FF0000'
  });
  const courses = [
    course(1, '每周课', 1, 1, 16, 0, '教一101'),
    course(2, '单周课', 2, 1, 15, 1, '教一102'),
    course(3, '双周课', 3, 2, 16, 2, '教一103'),
    course(4, '单次课', 4, 5, 5, 0, '教一104'),
    // 同一门课单双周分处两个教室, 以及同奇偶的两段
    course(5, '轮换课', 5, 1, 15, 1, '教二201'),
    course(6, '轮换课', 5, 2, 16, 2, '教二202'),
    course(7, '分段课', 6, 1, 7, 1, '教三301'),
    course(8, '分段课', 6, 11, 15, 1, '教三302')
  ];
  const result = parseSchedule(exportIcs(table, courses), 1, '#FF0000');
  assert.deepEqual(weekRows(result.courses), weekRows(courses));
});

test('ICS 导入: 单条 INTERVAL=2 事件按起始周奇偶定单双周, 只发生一次时按普通周次', () => {
  const { parseSchedule } = makeLoader(icsStubs())('parser/ScheduleParser');
  const event = (name, start, until) => ['BEGIN:VEVENT', `SUMMARY:${name}`, `DTSTART:${start}T080000`,
    `DTEND:${start}T094000`, `RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO;UNTIL=${until}T235959Z`,
    'DESCRIPTION:第1 - 2节', 'END:VEVENT'];
  const ics = ['BEGIN:VCALENDAR',
    ...event('基准', '20260302', '20260302'),
    // 第 2 周开始, 截止日落在不上课的周
    ...event('双周', '20260309', '20260413'),
    ...event('单周', '20260316', '20260413'),
    'END:VCALENDAR'].join('\r\n');
  const rows = parseSchedule(ics, 1, '#FF0000').courses
    .map((c) => [c.courseName, c.startWeek, c.endWeek, c.type]).sort();
  assert.deepEqual(rows, [['单周', 3, 7, 1], ['双周', 2, 7, 2], ['基准', 1, 1, 0]].sort());
});

// ───────────── 第一节闹钟 ─────────────

const pad2 = (n) => String(n).padStart(2, '0');
const isoDay = (d) => `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;

/** 提醒服务与偏好的替身; 课表数据、调休判定、日历预览都用真实源码 */
function makeAlarmHost(ledger) {
  const disk = new Map();
  if (ledger !== undefined) disk.set('sleepy_calendar_alarm_ledger', new Map([['calendar_alarm_reminder_ids', ledger]]));
  const host = { disk, live: new Map(), nextId: 100, transfers: [], cancelError: 0 };
  const agent = {
    ReminderType: { REMINDER_TYPE_CALENDAR: 1 },
    publishReminder: async (r) => { await null; const id = host.nextId++; host.live.set(id, r); return id; },
    cancelReminder: async (id) => {
      await null;
      if (host.cancelError > 0) throw Object.assign(new Error('cancel'), { code: host.cancelError });
      host.live.delete(id);
    },
  };
  const file = (name) => { if (!disk.has(name)) disk.set(name, new Map()); return disk.get(name); };
  const stubs = {
    '@ohos.reminderAgentManager': { __esModule: true, default: agent },
    '@ohos.resourceManager': {},
    '@kit.ArkData': { preferences: { getPreferencesSync: (_c, o) => ({
      getSync: (k, d) => file(o.name).has(k) ? file(o.name).get(k) : d,
      putSync: (k, v) => file(o.name).set(k, v), flush: async () => {}, flushSync() {} }) } },
    '@kit.AbilityKit': {}, '@kit.CalendarKit': { calendarManager: { getCalendarManager: () => ({}) } }, '@kit.CryptoArchitectureKit': { cryptoFramework: {} },
    '@kit.BasicServicesKit': { systemDateTime: {} }, '@kit.ArkTS': { util: {} },
    './AppPrefs': { AppPrefs: {}, getHolidayTransfers: () => host.transfers },
  };
  host.fresh = () => { host.load = makeLoader(stubs); return host.load('utils/CalendarAlarmScheduler.ets'); };
  host.ctx = { resourceManager: { getStringByNameSync: (n, ...a) => [n, ...a].join(' ') } };
  host.scheduler = new (host.fresh().CalendarAlarmScheduler)(host.ctx);
  host.titles = () => [...host.live.values()].map((r) => `${isoDay(new Date(r.dateTime.year, r.dateTime.month - 1, r.dateTime.day))} ${pad2(r.dateTime.hour)}:${pad2(r.dateTime.minute)} ${r.title}`).sort();
  return host;
}

const alarmRow = (date, extra = {}) => ({ date, start: '08:00', end: '09:40', courseName: '高数', teacher: '', room: 'A1', firstPeriodAlarm: true, ...extra });
const nextMonday = () => { const d = new Date(); d.setHours(0, 0, 0, 0); d.setDate(d.getDate() + 7 + ((8 - d.getDay()) % 7)); return d; };
const plus = (d, n) => new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);

test('第一节闹钟: 调休、停课与固定日期课程按日历预览的同一判定排', async () => {
  const h = makeAlarmHost();
  const { CourseEntity, TimeTableEntity } = h.load('model/ScheduleData.ets');
  const cal = h.load('utils/SystemCalendarManager.ets');
  const mon = nextMonday();
  const timeJson = JSON.stringify([{ node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' }]);
  const table = new TimeTableEntity({ id: 4, startDate: isoDay(mon), maxWeek: 2, timeJson });
  const course = (o) => new CourseEntity({ tableId: 4, startNode: 1, step: 2, startWeek: 1, endWeek: 1, ...o });
  const courses = [course({ id: 1, courseName: '周一课', day: 1 }), course({ id: 2, courseName: '周二课', day: 2 }),
    course({ id: 3, courseName: '讲座', day: 4, fixedDate: isoDay(plus(mon, 3)) })];
  // 周二放假, 周六补周二的课
  h.transfers = [{ segmentId: 's', sourceDate: isoDay(plus(mon, 1)), targetDate: isoDay(plus(mon, 5)) }];
  const options = new cal.CalendarImportOptions({ range: cal.CalendarImportRange.SEMESTER,
    applyHolidayTransfers: true, firstPeriodAlarmEnabled: true, firstPeriodAlarmMinutes: 20 });
  const rows = new cal.SystemCalendarManager(h.ctx).buildPreview(table, courses, options, mon).rows;
  const covered = await h.scheduler.schedule(table.id, rows, 20);
  assert.deepEqual(h.titles(), [`${isoDay(mon)} 07:40 周一课`, `${isoDay(plus(mon, 3))} 07:40 讲座`, `${isoDay(plus(mon, 5))} 07:40 周二课`]);
  assert.equal(covered, 3);
});

test('第一节闹钟: 非闹钟行不排, 提前量跨过零点归到前一天', async () => {
  const h = makeAlarmHost();
  const mon = nextMonday();
  await h.scheduler.schedule(1, [alarmRow(isoDay(mon), { start: '00:10' }), alarmRow(isoDay(plus(mon, 1)), { firstPeriodAlarm: false })], 20);
  assert.deepEqual(h.titles(), [`${isoDay(plus(mon, -1))} 23:50 高数`]);
});

test('第一节闹钟: 账本按课表区分, 重启后仍只撤自己的', async () => {
  const h = makeAlarmHost();
  const mon = isoDay(nextMonday());
  await h.scheduler.schedule(1, [alarmRow(mon, { courseName: '甲' })], 20);
  await h.scheduler.schedule(2, [alarmRow(mon, { courseName: '乙' })], 20);
  const again = new (h.fresh().CalendarAlarmScheduler)(h.ctx);
  await again.schedule(1, [alarmRow(mon, { courseName: '甲改' })], 20);
  assert.deepEqual(h.titles().map((t) => t.split(' ')[2]).sort(), ['乙', '甲改'].sort());
  await again.cancelForTables([1]);
  assert.deepEqual(h.titles().map((t) => t.split(' ')[2]), ['乙']);
  // 两张表同时改账本, 互不覆盖
  await Promise.all([again.schedule(3, [alarmRow(mon)], 20), again.schedule(4, [alarmRow(mon)], 20), again.cancelForTables([2])]);
  assert.equal(h.live.size, 2);
  await again.cancelForTables([3, 4]);
  assert.equal(h.live.size, 0);
});

test('第一节闹钟: 旧的数组账本能读能撤, 坏账本不影响重排, 撤销失败的编号留待下次', async () => {
  const h = makeAlarmHost('[7,8]');
  h.live.set(7, { title: '旧' }); h.live.set(8, { title: '旧' });
  const mon = isoDay(nextMonday());
  await h.scheduler.schedule(1, [alarmRow(mon)], 20);
  assert.ok(!h.live.has(7) && !h.live.has(8));
  assert.equal(h.live.size, 1);
  h.cancelError = 1700004;
  await h.scheduler.cancelForTables([1]);
  h.cancelError = 0;
  await h.scheduler.cancelForTables([1]);
  assert.equal(h.live.size, 0, '第一次没撤掉的要还在账本里');
  h.cancelError = 1700003;
  const gone = makeAlarmHost('{"1":[5]}');
  gone.cancelError = 1700003;
  await gone.scheduler.cancelForTables([1]);
  assert.deepEqual(JSON.parse(gone.disk.get('sleepy_calendar_alarm_ledger').get('calendar_alarm_reminder_ids')), {});
  const bad = makeAlarmHost('坏数据');
  assert.equal(await bad.scheduler.schedule(1, [alarmRow(mon)], 20), 1);
});

test('覆盖恢复中途失败时本机调休安排原样保留, 提交成功后才清掉', async () => {
  const seed = (env) => {
    env.fileOf('sleepy_prefs').set('holiday_transfer_5', TRANSFER);
    env.state.transfers.set(5, JSON.parse(TRANSFER));
  };
  const failed = loadBackupArchive({ local: [{ id: 5, name: '旧' }], failAt: 'courses' });
  seed(failed);
  await assert.rejects(failed.api.BackupArchive.importFrom(backupContext, packTwoTables(failed.codec), failed.api.BackupImportMode.OVERWRITE), /disk full/);
  assert.deepEqual(failed.state.tx, ['begin', 'rollback']);
  assert.equal(failed.fileOf('sleepy_prefs').get('holiday_transfer_5'), TRANSFER, '偏好里的调休安排不能丢');
  assert.equal(failed.state.transfers.get(5)?.length, 1, '进程内缓存也不能丢');
  const ok = loadBackupArchive({ local: [{ id: 5, name: '旧' }] });
  seed(ok);
  await ok.api.BackupArchive.importFrom(backupContext, packTwoTables(ok.codec), ok.api.BackupImportMode.OVERWRITE);
  assert.ok(!ok.fileOf('sleepy_prefs').has('holiday_transfer_5') && !ok.state.transfers.has(5), '旧课表的安排不能残留');
});

test('普通删除课表仍然同时清掉调休安排与闹钟', async () => {
  const env = loadBackupArchive({ local: [{ id: 5, name: '旧' }] });
  env.fileOf('sleepy_prefs').set('holiday_transfer_5', TRANSFER);
  await new env.ScheduleRepository().deleteTable(5);
  assert.ok(!env.fileOf('sleepy_prefs').has('holiday_transfer_5'));
  assert.deepEqual(env.state.cancelled, [[5]]);
});

test('覆盖恢复: 提交成功后才撤旧课表的闹钟, 中途失败则保留', async () => {
  const ok = loadBackupArchive({ local: [{ id: 5, name: '旧' }, { id: 6, name: '旧二' }] });
  await ok.api.BackupArchive.importFrom(backupContext, packTwoTables(ok.codec), ok.api.BackupImportMode.OVERWRITE);
  assert.deepEqual(ok.state.cancelled, [[5], [6]]);
  assert.deepEqual(ok.state.deleteArgs, [[5, false], [6, false]]);
  const failed = loadBackupArchive({ local: [{ id: 5, name: '旧' }], failAt: 'courses' });
  await assert.rejects(failed.api.BackupArchive.importFrom(backupContext, packTwoTables(failed.codec), failed.api.BackupImportMode.OVERWRITE));
  assert.deepEqual(failed.state.cancelled, []);
});

test('覆盖恢复: 包里没有课表时本机课表、调休安排与闹钟原样保留', async () => {
  const env = loadBackupArchive({ local: [{ id: 5, name: '旧' }] });
  env.fileOf('sleepy_prefs').set('holiday_transfer_5', TRANSFER);
  env.state.transfers.set(5, JSON.parse(TRANSFER));
  const empty = env.codec.encodeBackupPackage(
    { periodTables: [], importDrafts: [], timeTables: [], courses: [] },
    { sleepy_prefs: { theme_key: 'default' } }, 1).bytes;
  const report = await env.api.BackupArchive.importFrom(backupContext, empty, env.api.BackupImportMode.OVERWRITE);
  assert.deepEqual(env.state.tables.map((t) => t.id), [5]);
  assert.equal(env.fileOf('sleepy_prefs').get('holiday_transfer_5'), TRANSFER);
  assert.deepEqual(env.state.cancelled, []);
  assert.equal(report.tablesKept, true);
});

test('课表提交后设置恢复出错, 只标记设置失败而不是整次导入失败', async () => {
  const env = loadBackupArchive({ failAt: 'settings' });
  const report = await env.api.BackupArchive.importFrom(backupContext, packTwoTables(env.codec), env.api.BackupImportMode.OVERWRITE);
  assert.equal(report.settingsFailed, true);
  assert.equal(env.state.tables.length, 2);
});

test('删除课表、弃置新表、删除日程与关闭闹钟选项都撤掉该课表的闹钟', () => {
  const repo = read('model/ScheduleRepository.ets');
  assert.match(method(repo, '  async deleteTable('), /if \(purgeOutsideDb\) \{\s*await this\.deleteAndHandOver\(id\);[\s\S]*await this\.purgeTableSideData\(\[id\]\);\s*\} else \{/);
  assert.match(method(repo, '  private async swapTableSideData('), /scheduler\.cancelForTables\(\[entry\.tableId\]\)/);
  assert.match(method(repo, '  async discardNewTable('), /runInTransaction[\s\S]*await this\.cancelCalendarAlarms\(id\)/);
  assert.match(method(repo, '  private async cancelCalendarAlarms('), /new CalendarAlarmScheduler\(ctx\)\.cancelForTables\(\[id\]\)/);
  const dialog = read('components/CalendarImportDialog.ets');
  assert.match(method(dialog, '  private async deleteManaged('), /deleteManagedForTable\([\s\S]*alarmScheduler\.cancelForTables\(\[this\.table\.id\]\)/);
  assert.match(method(dialog, '  private async doImport('), /else \{\s*await this\.alarmScheduler\.cancelForTables\(\[this\.table\.id\]\)/);
});

// ───────────── 给用户看的文字按语言取 ─────────────

const HAN = /[\u4e00-\u9fff]/;

test('导入报错与警告跟随系统语言, 六种语言都有且参数一致', () => {
  const en = strings('en_US');
  const ctx = { resourceManager: { getStringByNameSync: (k, ...a) => {
    assert.ok(en.has(k), `缺少 ${k}`);
    return en.get(k).replace(/%(\d)\$[ds]/g, (_m, i) => String(a[i - 1])).replace(/%d/, () => String(a[0]));
  } } };
  const load = makeLoader({ '@kit.AbilityKit': {}, '../utils/AppPrefs': { prefsContextOrNull: () => ctx } });
  const { parseSchedule } = load('parser/ScheduleParser.ets');
  const bad = ['', '#sleepy-v9\nT|x', '{"courses":[]', 'a,b\n1,2', 'course,x\na,b', 'course,day\na,1', 'course,day,weeks\na,1,1-2',
    '<html><body>x</body></html>', '<html><table><tr><td>1</td></tr></table></html>', '#sleepy-v1\nC|x'];
  let failed = 0;
  for (const text of bad) {
    try { parseSchedule(text, 1); } catch (e) { failed++; assert.doesNotMatch(e.message, HAN, text); assert.doesNotMatch(e.message, /%\d/); }
  }
  assert.ok(failed >= 7, `应有多数样例报错, 实际 ${failed}`);
  const { warnings, tableName } = parseSchedule('#sleepy-v1 n=5\nTA|坏日期|99|40\nCMath|1|1-2|1-16||||||\nZ|foo|00', 1);
  assert.equal(tableName, 'A');
  assert.ok(warnings.length >= 3, JSON.stringify(warnings));
  for (const w of warnings) assert.doesNotMatch(w.replace('坏日期', ''), HAN);
  const base = strings('base');
  const keys = [...base.keys()].filter((k) => /^(parse_(err|warn|label|imported|unnamed)_|import_combo_needs)/.test(k));
  assert.ok(keys.length >= 24);
  const spec = (s) => (s.match(/%\d\$[ds]/g) ?? []).sort().join();
  for (const loc of LOCALES) for (const k of keys) assert.equal(spec(strings(loc).get(k) ?? '缺'), spec(base.get(k)), `${loc} ${k}`);
});

test('解析、导入写库与导入面板里没有写死的中文报错或警告', () => {
  for (const f of ['parser/ScheduleParser.ets', 'parser/SleepyNativeParser.ets', 'utils/ImportApplier.ets', 'components/ImportSheet.ets',
    'components/CalendarImportDialog.ets', 'components/ShareScheduleSheet.ets', 'components/PeriodTableShareSheet.ets', 'pages/ExportPage.ets', 'pages/BackupPage.ets', 'pages/BackupArchive.ets']) {
    const hits = read(f).split('\n').filter((l) => /(new Error|warnings\.push|showToast|tableName:|errorM\w*\s*=)/.test(l.replace(/\/\/.*/, '')) && /['"`][^'"`]*[\u4e00-\u9fff]/.test(l.replace(/\/\/.*/, '')));
    assert.deepEqual(hits.filter((l) => !l.includes('内部错误')), [], f);
  }
});

/** 按真实 string.json 取文字的上下文; 缺键时像系统接口一样抛错 */
function localeContext(locale) {
  const table = strings(locale);
  const days = JSON.parse(fs.readFileSync(path.join(ROOT, 'entry/src/main/resources', locale, 'element/strarray.json'), 'utf8'))
    .strarray.find((a) => a.name === 'day_names').value.map((v) => v.value);
  return { resourceManager: {
    getStringByNameSync: (k, ...a) => {
      if (!table.has(k)) throw new Error(`9001003 ${k}`);
      return table.get(k).replace(/%(\d)\$[ds]/g, (_m, i) => String(a[i - 1])).replace(/%d/, () => String(a[0]));
    },
    getStringArrayByNameSync: (k) => { assert.equal(k, 'day_names'); return days; },
  } };
}
const brokenContext = { resourceManager: {
  getStringByNameSync: () => { throw new Error('9001003'); }, getStringArrayByNameSync: () => { throw new Error('9001003'); },
} };
const anything = new Proxy(function () {}, {
  get: (_t, p) => (p === Symbol.toPrimitive ? () => '' : p === 'then' ? undefined : anything), apply: () => anything, construct: () => anything,
});
const textLoader = (ctx) => makeLoader({ '@kit.AbilityKit': {}, '@kit.ArkData': {}, '@kit.BasicServicesKit': {}, '@kit.ArkUI': {}, '@kit.ArkTS': anything,
  '../utils/AppPrefs': { prefsContextOrNull: () => ctx } });

function conflictLines(ctx, type, weeks = '') {
  const load = textLoader(ctx);
  const { CourseEntity, TimeTableEntity } = load('model/ScheduleData.ets');
  const { CourseOccurrences } = load('model/CourseOccurrence.ets');
  const make = (name) => new CourseEntity({ courseName: name, day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 5, type, selectedWeeks: weeks });
  const table = new TimeTableEntity({ name: 'T', startDate: '2026-09-07', maxWeek: 5, nodesPerDay: 4,
    timeJson: '[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"08:55","end":"09:40"}]' });
  return CourseOccurrences.conflictDetails([make('A')], [make('B')], table, []);
}

test('冲突明细整行跟随语言, 简体与安卓逐字一致, 取不到资源时仍可读', () => {
  assert.equal(conflictLines(localeContext('zh_CN'), 0)[0], '2026-09-07 · 周一 第1-2节 第1周 与「B」冲突');
  for (const loc of ['en_US', 'es_ES']) assert.doesNotMatch(conflictLines(localeContext(loc), 0)[0], HAN);
  assert.match(conflictLines(localeContext('en_US'), 0)[0], /Conflicts with B.*week 1$/);
  for (const ctx of [null, brokenContext]) assert.equal(conflictLines(ctx, 0)[0], '2026-09-07 · 周一 第1-2节 第1周 与「B」冲突');
});

test('周次文字的单双周、范围、逐周写法', () => {
  const of = (ctx) => textLoader(ctx)('utils/LocalizedText.ets').commonWeeksText;
  const zh = of(localeContext('zh_CN'));
  assert.deepEqual([zh('1-16', false, 0), zh('5', true, 0), zh('1-15', false, 1), zh('2-14', false, 2), zh('1,3,5', false, 0)],
    ['第1-16周', '第5周', '单周 第1-15周', '双周 第2-14周', '第1,3,5周']);
  const en = of(localeContext('en_US'));
  assert.deepEqual([en('1-16', false, 0), en('5', true, 0), en('1-15', false, 1), en('2-14', false, 2)],
    ['weeks 1-16', 'week 5', 'odd weeks: 1-15', 'even weeks: 2-14']);
  const bad = of(brokenContext);
  assert.equal(bad('1-15', false, 1), '单周 第1-15周');
  assert.doesNotMatch(method(read('components/ConflictDetailReport.ets').replace(/\n}\n/g, '\n  }\n'), 'function weekTextOf('), /['"`][^'"`]*[\u4e00-\u9fff]/);
});

test('节次表头跟随语言, 简体不变, 取不到资源时用原来的中文格式', () => {
  const of = (ctx) => textLoader(ctx)('utils/PeriodHeaderFormatter.ets').PeriodHeaderFormatter;
  for (const ctx of [localeContext('zh_CN'), null, brokenContext]) {
    const f = of(ctx);
    assert.deepEqual([f.fullLabel(3, 'arabic'), f.fullLabel(3, 'chinese'), f.range(1, 2, 'arabic'), f.range(1, 2, 'roman'), f.range(4, 4, 'arabic')],
      ['第3节', '第三节', '1-2节', 'Ⅰ-Ⅱ', '4']);
  }
  const en = of(localeContext('en_US'));
  assert.deepEqual([en.fullLabel(3, 'arabic'), en.range(1, 2, 'arabic')], ['Period 3', '1-2']);
  assert.equal(of(localeContext('zh_TW')).range(1, 2, 'arabic'), '1-2節');
});

test('日卡日期与智能作息分组标题不写死中文', () => {
  const src = read('components/CourseTableView.ets');
  const at = src.indexOf('function shortDateChinese(');
  const run = (ctx) => new Function('localizedText', `${ts.transpile(src.slice(at, src.indexOf('\n}\n', at) + 3))}; return shortDateChinese(new Date(2026, 8, 7));`)(
    textLoader(ctx)('utils/LocalizedText.ets').localizedText);
  assert.equal(run(localeContext('zh_CN')), '9月7日');
  assert.equal(run(localeContext('en_US')), '9/7');
  assert.equal(run(brokenContext), '9月7日');
  const head = (ctx, isBreak, opt) => {
    const src = read('components/SmartPeriodEditor.ets');
    const m = ts.transpileModule(`class R {${['headerTextAt', 'groupTitle'].map((n) => `${method(src, `  private ${n}(`)}\n  }\n`).join('')}}`, { compilerOptions: { target: 'ES2022' } }).outputText;
    const text = textLoader(ctx)('utils/LocalizedText.ets');
    const R = new Function('localizedText', `${m}; return R;`)(text.localizedText);
    return Object.assign(new R(), { config: { breaks: [opt], durations: [opt] } }).headerTextAt(isBreak, 0);
  };
  const opt = { minutes: 20, isLong: true, label: null };
  assert.equal(head(localeContext('zh_CN'), true, opt), '大课间 20 分钟');
  assert.equal(head(localeContext('en_US'), true, opt), 'Long break 20 minutes');
  assert.equal(head(localeContext('en_US'), false, { ...opt, isLong: false }), 'Short duration 20 minutes');
  assert.equal(head(brokenContext, false, opt), '长课时 20 分钟');
  assert.equal(head(localeContext('en_US'), true, { ...opt, label: '午休' }), '午休', '用户自己起的名字原样显示');
});

test('解析说明取不到资源时给可读文字, 不露出键名', () => {
  for (const ctx of [null, brokenContext]) {
    const { parserText } = textLoader(ctx)('parser/ParserText.ets');
    for (const args of [['parse_err_empty'], ['parse_err_csv_rows', 'x'], ['parse_unnamed_course'], ['pg_imported_table']]) {
      const text = parserText(...args);
      assert.ok(text.length > 0 && !/[a-z]+_[a-z]+/.test(text), text);
    }
  }
});

test('冲突周次的键六种语言齐全且参数一致', () => {
  for (const loc of LOCALES) for (const k of ['conflict_week_single', 'conflict_week_multi', 'conflict_week_odd', 'conflict_week_even']) {
    assert.match(strings(loc).get(k) ?? '', /%1\$s/, `${loc} ${k}`);
  }
});

test('内置节假日名称按语言显示, 未改名保存时写回原值', () => {
  const of = (ctx) => textLoader(ctx)('utils/HolidayNameText.ets');
  const en = of(localeContext('en_US'));
  assert.equal(en.holidayDisplayName('国庆节、中秋节'), 'National Day & Mid-Autumn Festival');
  assert.equal(en.holidayDisplayName('劳动节补班'), 'Labor Day (make-up workday)');
  assert.equal(en.holidayDisplayName('校庆补班'), '校庆补班', '不认识的名字整段原样');
  assert.equal(en.holidayDisplayName('春节、校庆'), '春节、校庆');
  assert.equal(en.holidayDisplayName(''), '');
  assert.equal(en.holidayNameToStore('国庆节', ' National Day '), '国庆节', '没改名就存原值');
  assert.equal(en.holidayNameToStore('国庆节', 'Trip'), 'Trip');
  assert.equal(en.holidayNameToStore('国庆节', ''), '');
  // 内置表里出现的每个名字: 简体与取不到资源时一字不变, 西语无汉字
  const names = new Set([...read('utils/HolidayRules.ets').matchAll(/\d{4}-\d\d-\d\d:([^|']+)/g)].map((m) => m[1]));
  assert.ok(names.size >= 10);
  for (const n of names) {
    for (const ctx of [localeContext('zh_CN'), null, brokenContext]) assert.equal(of(ctx).holidayDisplayName(n), n);
    for (const loc of ['en_US', 'es_ES']) assert.doesNotMatch(of(localeContext(loc)).holidayDisplayName(n), HAN, n);
  }
  const page = read('pages/HolidaySettingsPage.ets');
  assert.equal((page.match(/Text\((?:g|row\.seg|seg)\.name(?:\.trim\(\))?\.length > 0 \? holidayDisplayName\(/g) ?? []).length, 3);
  assert.match(page, /this\.editName = holidayDisplayName\(seg\.name\)/);
  assert.match(method(page, '  private saveRange('), /holidayNameToStore\(target\.name, this\.editName\)/);
});

// ───────────── 教务导入的失败原因 ─────────────

/** jw 目录里会经提示或弹窗显示的中文失败原因: 注入脚本与抛错语句里的字面量 */
function shownJwReasons() {
  const files = ['JwAhuCapture', 'JwBuaaCapture', 'JwCfNewFetchJs', 'JwChaoxingShareCapture', 'JwFduCapture', 'JwFetchRouting',
    'JwJsonSchoolCapture', 'JwLoginFetchJs', 'JwPagedSchoolCapture', 'JwSchoolApiCapture', 'JwSuesCaptureScript', 'JwTreewiseJsonCapture',
    'JwSgAssetBridge', 'JwUstcCapture', 'JwZfNewFetchJs', 'JwShsmuCaptureCalendar', 'JwCcibeParser', 'JwCppuParser', 'JwAicParser',
    'JwQzWithNodeParser', 'UcasDetailFetch', 'WakeUpShareClient', 'WakeUpShareProtocol', 'WakeUpV6170Crypto'];
  const found = new Set();
  for (const f of files) {
    for (const line of read(`jw/${f}.ets`).split('\n')) {
      if (/^\s*(\/\/|\*|\/\*)/.test(line) || !/(fail\(|err\(|throw|Error\(|err:|error = |reject\()/.test(line)) continue;
      for (const m of line.matchAll(/(?:fail|err|Error)\((?:'[A-Z_]+', ?)?(?:[^'"]*\? ?)?'([^']*)'(?: ?: ?'([^']*)')?|err: ?'([^']*)'/g)) {
        for (const t of [m[1], m[2], m[3]]) if (t && HAN.test(t) && !/^((读取)?第 ?|页面)$/.test(t)) found.add(t.endsWith('HTTP ') ? `${t}500` : t);
      }
    }
  }
  return [...found];
}

test('教务失败原因都能归类, 其他语言不露中文, 简体保留原来的详细文字', () => {
  const of = (ctx) => textLoader(ctx)('jw/JwErrorText.ets');
  const reasons = shownJwReasons();
  assert.ok(reasons.length > 200, `只找到 ${reasons.length} 条`);
  const generic = strings('en_US').get('jw_reason_other').split('%')[0];
  const [zh, none, broken, en, es] = [localeContext('zh_CN'), null, brokenContext, localeContext('en_US'), localeContext('es_ES')].map(of);
  const missed = reasons.filter((r) => HAN.test(en.jwErrorText(r)) || en.jwErrorText(r).startsWith(generic));
  assert.deepEqual(missed, []);
  for (const r of reasons) {
    for (const m of [zh, none, broken]) assert.equal(m.jwErrorText(r), r);
    assert.doesNotMatch(es.jwErrorText(r), HAN, r);
  }
});

test('教务失败原因的归类抽查: 登录、状态码、学期、日期、未知文字', () => {
  const { jwErrorText: t, sgInputErrorText: s } = textLoader(localeContext('en_US'))('jw/JwErrorText.ets');
  assert.match(t('登录态已失效，请重新登录'), /sign in again/i);
  assert.match(t('课表请求失败 HTTP 502'), /HTTP 502/);
  assert.match(t('WISEDU_HTTP_500：接口'), /HTTP 500/);
  assert.match(t('课表读取超时，请重试'), /too long/i);
  assert.match(t('当前选择了多个学期，请只选择一个学期后再导入'), /one semester/i);
  assert.match(t('当前学期数据格式异常'), /incomplete|unexpected/i);
  assert.match(t('采集期间学期发生变化'), /changed/i);
  assert.match(t('第一周日期必须覆盖全部已采集课程，请核对开学日期'), /first week/i);
  assert.match(t('协议 abc 暂不支持'), /abc/);
  assert.match(t('parser 解析异常: Error: 缺少学期标识'), /incomplete|unexpected/i);
  assert.match(t('parser 解析异常: Error: Unexpected token'), /Unexpected token/);
  assert.match(t('系统维护中'), /系统维护中/, '学校自己返回的说明要保留');
  assert.equal(t('Failed to fetch'), 'Failed to fetch');
  assert.equal(t(''), '');
  // 适配脚本自己写的校验说明原样显示, 只换掉应用内置的几句
  const bridge = read('jw/JwSgAssetBridge.ets');
  const built = [...bridge.slice(bridge.indexOf('respond: function')).matchAll(/error = '([^']+)'|validation : '([^']+)'/g)].map((m) => m[1] ?? m[2]);
  assert.equal(built.length, 6);
  for (const b of built) assert.doesNotMatch(s(b), HAN, b);
  assert.equal(s('学号应为十位'), '学号应为十位');
});

test('教务解析与日期校验的抛错在来源处就换成当前语言', () => {
  const load = textLoader(localeContext('en_US'));
  const { JwShsmuCaptureCalendar: C } = load('jw/JwShsmuCaptureCalendar.ets');
  for (const run of [() => C.bind('[]', '2026-09-07', 'x'), () => C.bind('{"sleepyShsmuCapture":true}', 'bad', 'x'),
    () => C.bind('{"sleepyShsmuCapture":true}', '2026-09-07', 'x'), () => C.rebase([], 'bad', '2026-09-07')]) {
    assert.throws(run, (e) => e.message.length > 0 && !HAN.test(e.message));
  }
  const vm2 = read('jw/JwImportViewModel.ets');
  assert.match(vm2, /new JwParseException\(jwErrorText\('协议 ' \+ protocolType \+ ' 暂不支持'\), \[unknown\]\)/);
  assert.match(vm2, /new JwParseException\(jwErrorText\('parser 解析异常: Error: ' \+ detail\), \[attempt\]\)/);
  assert.match(vm2, /matchedFeatures\(\), 'Error: ' \+ detail\)/, '诊断用的原文不变');
  assert.match(vm2, /localizedText\('jw_reason_course_slot', '课程的星期、节次或周次无效：' \+ jw\.name, jw\.name\)/);
  assert.match(vm2, /localizedText\('jw_reason_course_time', '课程起止时间无效：' \+ jw\.name, jw\.name\)/);
  assert.doesNotMatch(read('jw/UcasDetailFetch.ets'), /new Error\('课程/);
  assert.match(read('components/ImportSheet.ets'), /fetchShareCode\(text\)/);
  assert.match(read('jw/JwSgAssetInteraction.ets'), /current\.error = message/);
  assert.doesNotMatch(read('jw/JwSgAssetInteraction.ets'), /getContext\(this\)/, '普通类里拿不到页面 context');
});

test('校园网与强智提示用资源键, 简体文字与原字面量一致', () => {
  const src = textLoader(null)('jw/JwDiagMapper.ets').JwDiagMapper;
  const zh = strings('zh_CN');
  assert.equal(zh.get('jw_diag_campus_vpn_hint'), src.CAMPUS_VPN_HINT);
  assert.equal(zh.get('jw_diag_qz_vpn_hint'), src.QZ_VPN_HINT);
  const run = (rm, url, type) => src.map(rm, 'SESSION_EXPIRED', [], { name: 'A', url, type });
  const en = localeContext('en_US').resourceManager;
  assert.doesNotMatch(run(en, 'https://jw.ahu.edu.cn/', null), HAN);
  assert.doesNotMatch(run(en, 'https://x.edu.cn/', 'qz'), HAN);
  const partial = { getStringByNameSync: (k) => { if (k.includes('vpn')) throw new Error('9001003'); return 'B'; } };
  assert.equal(run(partial, 'https://jw.ahu.edu.cn/', null), `B\n\n${src.CAMPUS_VPN_HINT}`);
});

test('教务失败原因与导入页待接入的键六种语言齐全', () => {
  const keys = [...strings('en_US').keys()].filter((k) => k.startsWith('jw_reason_') || k.startsWith('jw_dump_') || k.startsWith('jw_combo_'));
  assert.ok(keys.length >= 20);
  const args = (v) => (v.match(/%\d\$[ds]/g) ?? []).sort().join();
  for (const loc of LOCALES) for (const k of keys) {
    const v = strings(loc).get(k) ?? '';
    assert.ok(v.length > 0, `${loc} ${k}`);
    assert.equal(args(v), args(strings('en_US').get(k)), `${loc} ${k}`);
  }
});

test('教务导入两页: 提示不写死中文, 采集失败原因经多语言转换后显示', () => {
  for (const f of ['pages/imports/JwImportPage.ets', 'pages/imports/JwWebViewLoginScreen.ets']) {
    // 只有诊断结果里的原文可以保留中文, 界面不显示它
    const bad = read(f).split('\n').filter((l) => !/^\s*(\/\/|\*|\/\*)/.test(l) && !/console\.|解析抓取结果失败|fail\('采集期间/.test(l) && /'[^']*[\u4e00-\u9fff][^']*'/.test(l.replace(/\/\/.*$/, '')));
    assert.deepEqual(bad, [], f);
  }
  const login = read('pages/imports/JwWebViewLoginScreen.ets');
  assert.match(login, /err !== '' \? jwErrorText\(err\)/);
  assert.match(login, /hint === WRONG_PAGE_HINT \|\| hint === NO_FRAME_HINT\) \{\s*hint = jwErrorText\(hint\)/);
  const capture = read('jw/JwWebViewFrameCapture.ets');
  const en = textLoader(localeContext('en_US'))('jw/JwErrorText.ets');
  for (const k of ['NO_FRAME_HINT', 'WRONG_PAGE_HINT']) {
    const raw = capture.match(new RegExp(`${k}: string = '([^']+)'`))[1];
    assert.equal(en.jwErrorText(raw), strings('en_US').get('jw_reason_open_page'));
  }
});

test('ICS 导出按节次号取时间: 课前节次排在作息表最前时正课时间不错位', () => {
  const load = makeLoader(icsStubs());
  const { CourseEntity, TimeTableEntity } = load('model/ScheduleData');
  const { exportIcs } = load('parser/ScheduleExporter');
  const table = new TimeTableEntity({
    id: 1, name: 'T', startDate: '2026-03-02', maxWeek: 16, nodesPerDay: 2,
    timeJson: JSON.stringify([{ node: 0, start: '07:00', end: '07:40', edge: 'before' },
      { node: 1, start: '08:00', end: '08:45' }, { node: 2, start: '08:55', end: '09:40' }])
  });
  const course = new CourseEntity({ id: 1, tableId: 1, courseName: 'A', day: 1, startNode: 1, step: 2,
    startWeek: 1, endWeek: 16 });
  const ics = exportIcs(table, [course]);
  assert.match(ics, /DTSTART:20260302T080000/);
  assert.match(ics, /DTEND:20260302T094000/);
});

test('ICS 导出再导入: 教室或教师为空时其余字段不串行', () => {
  const load = makeLoader(icsStubs());
  const { CourseEntity, TimeTableEntity } = load('model/ScheduleData');
  const { exportIcs } = load('parser/ScheduleExporter');
  const { parseSchedule } = load('parser/ScheduleParser');
  const table = new TimeTableEntity({ id: 1, name: 'T', startDate: '2026-03-02', maxWeek: 16, nodesPerDay: 2,
    timeJson: '[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"08:55","end":"09:40"}]' });
  const course = (id, courseName, extra) => new CourseEntity({ id, tableId: 1, courseName, day: id,
    startNode: 1, step: 2, startWeek: 1, endWeek: 16, ...extra });
  const courses = [
    course(1, '无教室', { teacher: '张老师' }),
    course(2, '无教师有时间', { room: '教一101', ownTime: true, startTime: '18:00', endTime: '19:30' }),
    course(3, '只有时间', { ownTime: true, startTime: '20:00', endTime: '21:00' })
  ];
  const fields = (rows) => rows.map((c) => [c.courseName, c.room, c.teacher, c.ownTime, c.startTime, c.endTime])
    .sort((a, b) => a[0].localeCompare(b[0]));
  const result = parseSchedule(exportIcs(table, courses), 1, '#FF0000');
  assert.deepEqual(fields(result.courses), fields(courses));
});

test('ICS 导出指定周次课程: 只生成选中的周, 事件 UID 不重复', () => {
  const load = makeLoader(icsStubs());
  const { CourseEntity, TimeTableEntity } = load('model/ScheduleData');
  const { exportIcs } = load('parser/ScheduleExporter');
  const { parseSchedule } = load('parser/ScheduleParser');
  const table = new TimeTableEntity({ id: 1, name: 'T', startDate: '2026-03-02', maxWeek: 16, nodesPerDay: 2,
    timeJson: '[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"08:55","end":"09:40"}]' });
  // 没有教室的课程同样要能再导入, 不能在合并分段时被丢掉
  for (const room of ['R', '']) {
    const course = new CourseEntity({ id: 7, tableId: 1, courseName: 'A', room, day: 1, startNode: 1,
      step: 2, startWeek: 1, endWeek: 12, type: 3, selectedWeeks: '1,2,5,9,10' });
    const ics = exportIcs(table, [course]);
    const uids = ics.match(/^UID:.*$/gm);
    assert.equal(new Set(uids).size, uids.length);
    const weeks = [];
    for (const row of parseSchedule(ics, 1, '#FF0000').courses) {
      for (let week = 1; week <= 12; week++) if (row.inWeek(week)) weeks.push(week);
    }
    assert.deepEqual(weeks.sort((a, b) => a - b), [1, 2, 5, 9, 10], room);
  }
});

test('WakeUp JSON 与分享文本往返保留备注、简称和课程分组', () => {
  const load = makeLoader(icsStubs());
  const { CourseEntity, TimeTableEntity } = load('model/ScheduleData');
  const { exportWakeUpJson, exportWakeUpShareText } = load('parser/ScheduleExporter');
  const { parseSchedule } = load('parser/ScheduleParser');
  const table = new TimeTableEntity({ id: 1, name: 'T', startDate: '2026-03-02', maxWeek: 16, nodesPerDay: 2,
    timeJson: '[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"08:55","end":"09:40"}]' });
  const course = new CourseEntity({ id: 1, groupId: 'g-1', tableId: 1, courseName: '高等数学', alias: '高数',
    note: '带计算器', day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16 });
  for (const text of [exportWakeUpJson(table, [course]), exportWakeUpShareText(table, [course])]) {
    const [row] = parseSchedule(text, 1, '#FF0000').courses;
    assert.deepEqual([row.note, row.alias, row.groupId], ['带计算器', '高数', 'g-1']);
  }
});

test('教务网页主页面加载失败时给出可见提示, 开始加载新页面后清除', () => {
  const src = read('pages/imports/JwWebViewLoginScreen.ets');
  const handler = src.slice(src.indexOf('.onErrorReceive('), src.indexOf('.onInterceptRequest('));
  assert.match(handler, /isMainFrame\(\)\)\s*\{\s*this\.webError = /);
  const begin = src.slice(src.indexOf('.onPageBegin('), src.indexOf('.onPageEnd('));
  assert.match(begin, /this\.webError = ''/);
  assert.ok(src.indexOf('Text(this.webError)') < src.indexOf('.layoutWeight(1)', src.indexOf('.onErrorReceive(')), '提示要画在网页区域内');
  for (const loc of LOCALES) assert.ok((strings(loc).get('jw_web_load_failed') ?? '').length > 0, loc);
});

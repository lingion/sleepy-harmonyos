// 分享、导入导出、备份、日历导入的真机可用性契约。
// 能执行的纯逻辑直接执行 .ets 源码, 原生接口用按 SDK 声明行为编写的替身;
// 只能在界面里体现的约束用源码结构断言。
import assert from 'node:assert/strict';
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
    /exceeds share link limit/);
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
  for (const [file, signature] of [['pages/ExportPage.ets', 'private async doShareWebLink()'],
    ['components/ShareScheduleSheet.ets', 'private async shareWebLink()']]) {
    const method = body(read(file), signature);
    assert.match(method, /share_link_generate_failed/, file);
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
    assert.ok(build.indexOf("backgroundColor('#52000000')") < build.indexOf('this.hide()'), file);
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
  const calendar = body(page, 'private async openCalendarImport()');
  assert.match(calendar, /dialogShownResults/);
  assert.match(calendar, /requestPermissionOnSetting/);
});

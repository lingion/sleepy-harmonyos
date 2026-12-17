// AGC 1.1.0 复审「应用功能」运行时三问题契约 (2026-12-17)
//
// 审核原文 (测试机 HUAWEI Mate 80 Pro / HarmonyOS 7.0.0 / API 26):
//   1. 课表管理-备份与导出: 分享网页预览链接提示复制失败
//   2. 我的-课表数/课程数/作息表数: 数据一直显示 0
//   3. 课表管理-作息表管理-编辑-手动模式: 添加一节后无法填写时间
// 2026-12-16 整改包 (versionCode 10101) 三项都没修好: 当时的根因全凭静态推测, 且「真机未验证」。
// 本文件锁真正的根因。三条都是「静态契约测试与构建都看不见、只有真机运行时才暴露」的平台语义:
//
//   A. cryptoFramework ParamsSpec.algName 必须是 'GcmParamsSpec'。
//      OpenHarmony security_crypto_framework napi_utils.cpp GetParamsSpecFromNapiValue 只认
//      IvParamsSpec / GcmParamsSpec / CcmParamsSpec, 其它值直接 return false, napi_cipher.cpp
//      随即抛 401 "get napi paramsSpec failed!"。加密态 authTag 由底层自行分配
//      (GetGcmParamsSpec 的 ENCRYPT_MODE 分支), 所以 12-16 把 authTag 改成 16 字节占位不是根因。
//   B. 按值传参的 @Builder 不随状态刷新 (官方 @Builder 文档「按值传递参数」; ScheduleDisplayPage
//      2026-12-14 运行时实测同一现象)。「我的」页计数在 aboutToAppear 里异步读库, 首帧恒为 0,
//      经按值 StatItem 渲染后再不更新。
//   C. CustomDialogController 的 builder 必须是函数。ets-loader process_ui_syntax 只在 builder
//      初值是 @CustomDialog 组件调用时才把它改写成函数; 写成 this.XxxBuilder() 会在构造时直接
//      执行 Builder, builder 变成 undefined, js_custom_dialog_controller.cpp 的 JsOpenDialog 见
//      jsBuilderFunction_ 为空直接 return, 点了没反应, 表现为「无法填写时间」。
//      同源的还有教务导入的配置确认弹窗 (JwImportPage 自 2026-08 基线起就是 this.ConfigDialogBuilder()),
//      页面内 @Builder 体量太大、不能抽成独立 @CustomDialog, 改走 BuilderDialogHost 宿主。
//
// 红绿: AGC_RUNTIME_CONTRACT_ROOT 指向 git archive HEAD 导出的整改前树时必须红, 工作树必须绿。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import nodeCrypto from 'node:crypto';
import nodeZlib from 'node:zlib';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = process.env.AGC_RUNTIME_CONTRACT_ROOT ?? harmonyRoot.pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const read = (relative) => fs.readFileSync(path.join(ROOT, relative), 'utf8');

const CODEC = 'entry/src/main/ets/parser/SleepyShareLinkCodec.ets';
const MINE = 'entry/src/main/ets/pages/MinePage.ets';
const ETS_ROOT = 'entry/src/main/ets';

// ─────────────────────────── A. 分享链接 GCM ───────────────────────────

const OHOS_PARAMS_SPEC_NAMES = ['IvParamsSpec', 'GcmParamsSpec', 'CcmParamsSpec'];

function businessError(code, message) {
  return Object.assign(new Error(message), { code });
}

/** 镜像 OpenHarmony napi_utils.cpp GetParamsSpecFromNapiValue / GetGcmParamsSpec 的入参校验, 底层用 node:crypto 真加解密 */
function makeCryptoFramework() {
  return {
    CryptoMode: { ENCRYPT_MODE: 0, DECRYPT_MODE: 1 },
    createRandom: () => ({
      generateRandomSync: (length) => ({ data: new Uint8Array(nodeCrypto.randomBytes(length)) })
    }),
    createSymKeyGenerator: (algName) => {
      assert.equal(algName, 'AES128');
      return { convertKey: async (blob) => ({ data: Uint8Array.from(blob.data) }) };
    },
    createCipher: (transformation) => {
      assert.equal(transformation, 'AES128|GCM|PKCS7');
      let encrypting = false;
      let engine = null;
      return {
        async init(mode, key, params) {
          if (params === null || params === undefined || !OHOS_PARAMS_SPEC_NAMES.includes(params.algName)) {
            throw businessError(401, 'get napi paramsSpec failed!');
          }
          if (params.algName !== 'GcmParamsSpec') {
            throw businessError(401, 'GCM cipher needs a GcmParamsSpec');
          }
          if (!params.iv?.data || params.iv.data.length !== 12 || !params.aad?.data) {
            throw businessError(401, 'get iv/aad failed!');
          }
          encrypting = mode === 0;
          const iv = Buffer.from(params.iv.data);
          if (encrypting) {
            engine = nodeCrypto.createCipheriv('aes-128-gcm', Buffer.from(key.data), iv);
          } else {
            if (!params.authTag?.data || params.authTag.data.length !== 16) {
              throw businessError(401, 'get tag failed!');
            }
            engine = nodeCrypto.createDecipheriv('aes-128-gcm', Buffer.from(key.data), iv);
            engine.setAuthTag(Buffer.from(params.authTag.data));
          }
          engine.setAAD(Buffer.from(params.aad.data));
        },
        async update(blob) {
          return { data: new Uint8Array(engine.update(Buffer.from(blob.data))) };
        },
        async doFinal(blob) {
          assert.equal(blob, null);
          const tail = engine.final();
          return { data: new Uint8Array(encrypting ? engine.getAuthTag() : tail) };
        }
      };
    }
  };
}

/** @ohos.zlib 的最小镜像: 一次性压缩/解压, 再按 availableOut 分块吐出 */
function makeZlib() {
  const ReturnStatus = { OK: 0, STREAM_END: 1 };
  const drain = (strm, produce) => {
    if (strm.pending === undefined) {
      strm.pending = produce(Buffer.from(new Uint8Array(strm.nextIn, 0, strm.availableIn)));
      strm.cursor = 0;
    }
    const count = Math.min(strm.availableOut, strm.pending.length - strm.cursor);
    new Uint8Array(strm.nextOut).set(strm.pending.subarray(strm.cursor, strm.cursor + count), 0);
    strm.cursor += count;
    strm.availableOut -= count;
    return strm.cursor >= strm.pending.length ? ReturnStatus.STREAM_END : ReturnStatus.OK;
  };
  return {
    ReturnStatus,
    CompressLevel: { COMPRESS_LEVEL_BEST_COMPRESSION: 9 },
    CompressMethod: { DEFLATED: 8 },
    MemLevel: { MEM_LEVEL_DEFAULT: 8 },
    CompressStrategy: { COMPRESS_STRATEGY_DEFAULT_STRATEGY: 0 },
    CompressFlushMode: { NO_FLUSH: 0, FINISH: 4 },
    createZip: async () => ({
      getZStream: async () => ({}),
      deflateInit2: async (_strm, _level, _method, windowBits) => {
        assert.equal(windowBits, -15, 'raw DEFLATE (nowrap) 对齐 Android Deflater(nowrap=true)');
        return ReturnStatus.OK;
      },
      deflate: async (strm) => drain(strm, (input) => nodeZlib.deflateRawSync(input)),
      deflateEnd: async () => ReturnStatus.OK,
      inflateInit2: async (_strm, windowBits) => {
        assert.equal(windowBits, -15);
        return ReturnStatus.OK;
      },
      inflate: async (strm) => drain(strm, (input) => nodeZlib.inflateRawSync(input)),
      inflateEnd: async () => ReturnStatus.OK
    })
  };
}

function makeUtil() {
  return {
    Base64Helper: class {
      encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); }
      decodeSync(text) { return new Uint8Array(Buffer.from(text, 'base64')); }
    },
    TextEncoder: class {
      encodeInto(text) { return new Uint8Array(Buffer.from(text, 'utf8')); }
    },
    TextDecoder: { create: () => ({ decodeToString: (bytes) => Buffer.from(bytes).toString('utf8') }) }
  };
}

function loadCodec() {
  const stubs = {
    '@kit.CryptoArchitectureKit': { cryptoFramework: makeCryptoFramework() },
    '@kit.BasicServicesKit': { zlib: makeZlib() },
    '@kit.ArkTS': { util: makeUtil() },
    '../model/ScheduleData': {},
    './SleepyNativeExporter': { exportRawBody: () => '#sleepy-v1\nstub' }
  };
  const filename = path.join(ROOT, CODEC);
  const module = { exports: {} };
  const compiled = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const requireStub = (specifier) => {
    assert.ok(Object.prototype.hasOwnProperty.call(stubs, specifier), `Native dependency without stub: ${specifier}`);
    return stubs[specifier];
  };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
    requireStub, module, module.exports);
  return module.exports;
}

// 约 9KB 近随机正文: 压缩后跨多个 4096 输出块, 覆盖分块循环
const SAMPLE_BODY = `#sleepy-v1\n${nodeCrypto.randomBytes(9000).toString('base64')}\n`;

test('A1 encodeToken 在 OpenHarmony ParamsSpec 严格校验下可用, 且与 Web/Android 线缆协议互通', async () => {
  const codec = loadCodec();
  const token = await codec.encodeToken(SAMPLE_BODY);
  assert.match(token, /^[A-Za-z0-9_-]+$/);

  // 独立复核线缆协议: [0x01] || IV(12) || ciphertext || tag(16), AES-128-GCM, AAD = "sleepy-share-v1",
  // 密钥 = SHA-256("sleepy-web-share-v1-key")[0..15], 明文 = raw DEFLATE(UTF-8)
  const key = nodeCrypto.createHash('sha256').update('sleepy-web-share-v1-key').digest().subarray(0, 16);
  const envelope = Buffer.from(token.replace(/-/g, '+').replace(/_/g, '/'), 'base64');
  assert.equal(envelope[0], 0x01);
  const sealed = envelope.subarray(13);
  const decipher = nodeCrypto.createDecipheriv('aes-128-gcm', key, envelope.subarray(1, 13));
  decipher.setAAD(Buffer.from('sleepy-share-v1'));
  decipher.setAuthTag(sealed.subarray(sealed.length - 16));
  const plain = nodeZlib.inflateRawSync(
    Buffer.concat([decipher.update(sealed.subarray(0, sealed.length - 16)), decipher.final()]));
  assert.equal(plain.toString('utf8'), SAMPLE_BODY.trim());
});

test('A2 decodeToken 往返还原, encodeLink 生成网页预览链接', async () => {
  const codec = loadCodec();
  const link = await codec.encodeLink(SAMPLE_BODY);
  assert.ok(link.startsWith('https://sleepy.is-my.app/preview/#share='), link.slice(0, 60));
  const token = codec.extractToken(link);
  assert.ok(token !== null && token.length > 0);
  assert.equal(await codec.decodeToken(token), SAMPLE_BODY.trim());
});

test("A3 编码与解码两处 GcmParamsSpec 的 algName 都必须是 'GcmParamsSpec'", () => {
  const codec = read(CODEC);
  assert.ok(!/algName:\s*'GCM'/.test(codec), "algName: 'GCM' 不是合法的 ParamsSpec 类型名, init 会抛 401");
  assert.equal((codec.match(/algName:\s*'GcmParamsSpec'/g) ?? []).length, 2);
  const mirror = makeCryptoFramework().createCipher('AES128|GCM|PKCS7');
  return assert.rejects(
    mirror.init(0, { data: new Uint8Array(16) }, {
      algName: 'GCM', iv: { data: new Uint8Array(12) }, aad: { data: new Uint8Array(1) }, authTag: { data: new Uint8Array(16) }
    }),
    (error) => error.code === 401,
    '镜像自检: 与 napi_utils.cpp 一致, 非法 algName 必须被拒');
});

// ─────────────────────────── B. 我的页统计 ───────────────────────────

test('B1 我的页统计格走对象字面量按引用传参 (按值 @Builder 不随计数刷新)', () => {
  const mine = read(MINE);
  assert.match(mine, /interface MineStatItemParams \{\s*value: string;\s*label: ResourceStr;\s*url: string;\s*\}/);
  assert.match(mine, /@Builder\s+StatItem\(\$\$: MineStatItemParams\)/);
  const start = mine.indexOf('StatsCard() {');
  assert.ok(start >= 0, 'StatsCard 结构变化');
  const card = mine.slice(start, matchingBrace(mine, mine.indexOf('{', start)) + 1);
  for (const field of ['tableCount', 'courseCount', 'periodTableCount']) {
    assert.ok(card.includes('value: `${this.' + field + '}`'), `StatsCard 必须以 { value: \`\${this.${field}}\` } 对象字面量传入`);
  }
  assert.ok(!/this\.StatItem\(\s*[`'"]/.test(mine), '不得再以位置参数按值传入统计值');
});

test('B2 MinePage.aboutToAppear 在首个 await 之前同步写 versionName (关于行按值渲染, 首帧就要有版本号)', () => {
  const mine = read(MINE);
  // 去掉行注释: 注释里提到 await 不能算首个 await
  const appear = (mine.match(/async aboutToAppear\(\): Promise<void> \{[\s\S]*?\n  \}/)?.[0] ?? '')
    .replace(/\/\/.*$/gm, '');
  assert.ok(appear.length > 0);
  const versionAt = appear.indexOf('this.versionName = getVersionName();');
  const firstAwait = appear.indexOf('await ');
  assert.ok(versionAt >= 0 && firstAwait >= 0, 'aboutToAppear 结构变化');
  assert.ok(versionAt < firstAwait, 'versionName 必须先于首个 await 赋值');
});

// ─────────────────────────── C. 自定义弹窗宿主 ───────────────────────────

function walkEts(dir, out = []) {
  for (const name of fs.readdirSync(dir)) {
    const full = path.join(dir, name);
    if (fs.statSync(full).isDirectory()) {
      walkEts(full, out);
    } else if (name.endsWith('.ets')) {
      out.push(full);
    }
  }
  return out;
}

function matchingBrace(text, openIndex) {
  let depth = 0;
  for (let i = openIndex; i < text.length; i++) {
    if (text[i] === '{') {
      depth++;
    } else if (text[i] === '}') {
      depth--;
      if (depth === 0) return i;
    }
  }
  return -1;
}

/**
 * 去掉 // 与块注释 (尊重字符串字面量, 保留换行): 扫描只看真实代码。
 * 注释里的示例代码 (如 BuilderDialogHost 头注释里的 new CustomDialogController({ ... })) 既不能算违规, 也不能算合规。
 */
function stripComments(text) {
  let out = '';
  let i = 0;
  while (i < text.length) {
    const c = text[i];
    const next = text[i + 1];
    if (c === '/' && next === '/') {
      while (i < text.length && text[i] !== '\n') {
        out += ' ';
        i++;
      }
    } else if (c === '/' && next === '*') {
      out += '  ';
      i += 2;
      while (i < text.length && !(text[i] === '*' && text[i + 1] === '/')) {
        out += text[i] === '\n' ? '\n' : ' ';
        i++;
      }
      out += '  ';
      i += 2;
    } else if (c === "'" || c === '"' || c === '`') {
      out += c;
      i++;
      while (i < text.length && text[i] !== c) {
        if (text[i] === '\\') {
          out += text[i];
          i++;
        }
        out += text[i] ?? '';
        i++;
      }
      out += text[i] ?? '';
      i++;
    } else {
      out += c;
      i++;
    }
  }
  return out;
}

function scanDialogs() {
  const base = path.join(ROOT, ETS_ROOT);
  const dialogs = new Map();
  const sites = [];
  for (const file of walkEts(base)) {
    const raw = fs.readFileSync(file, 'utf8');
    if (!raw.includes('CustomDialog')) continue;
    const text = stripComments(raw);
    const rel = path.relative(base, file);
    for (const m of text.matchAll(/@CustomDialog\s+(?:export\s+)?struct\s+(\w+)\s*\{/g)) {
      const open = text.indexOf('{', m.index);
      dialogs.set(m[1], { rel, body: text.slice(open, matchingBrace(text, open) + 1) });
    }
    for (const m of text.matchAll(/new CustomDialogController\(\{/g)) {
      const open = text.indexOf('{', m.index);
      const options = text.slice(open, matchingBrace(text, open) + 1);
      const builder = options.match(/builder:\s*([A-Za-z_][\w.]*)\s*\(/)?.[1] ?? null;
      sites.push({ rel, builder });
    }
  }
  return { dialogs, sites };
}

test('C1 全仓 CustomDialogController.builder 必须是 @CustomDialog 组件调用, 不得写成 this.XxxBuilder()', () => {
  const { dialogs, sites } = scanDialogs();
  assert.ok(sites.length >= 4, `应扫到至少 4 处 CustomDialogController, 实际 ${sites.length}`);
  const violations = sites
    .filter((site) => site.builder === null || site.builder.includes('.') || !dialogs.has(site.builder))
    .map((site) => `${site.rel}: builder = ${site.builder}`);
  assert.deepEqual(violations, [],
    'builder 非函数时 JsOpenDialog 直接 return, 弹窗永远打不开; 请改为 @CustomDialog 组件调用');
});

test('C2 教务导入配置弹窗 (页面内 @Builder) 经 BuilderDialogHost 承载, 不再直接把 Builder 当 builder', () => {
  const jw = read(`${ETS_ROOT}/pages/imports/JwImportPage.ets`);
  assert.match(jw, /import \{ BuilderDialogHost \} from '\.\.\/\.\.\/components\/BuilderDialogHost';/);
  assert.match(jw, /builder: BuilderDialogHost\(\{ content: \(\): void => \{ this\.ConfigDialogBuilder\(\); \} \}\)/);
  assert.ok(!/builder:\s*this\.ConfigDialogBuilder\(\)/.test(stripComments(jw)));

  const host = read(`${ETS_ROOT}/components/BuilderDialogHost.ets`);
  assert.match(host, /@CustomDialog\s+export struct BuilderDialogHost/);
  assert.match(host, /controller\?: CustomDialogController;/);
  assert.match(host, /@BuilderParam content: \(\) => void = builderDialogHostEmpty;/);
  assert.match(host, /build\(\) \{\s*this\.content\(\);\s*\}/);
});

test('C3 @CustomDialog 组件必须声明 CustomDialogController 类型成员 (ets-loader 校验)', () => {
  const { dialogs } = scanDialogs();
  for (const name of ['MaterialTimePickerDialog', 'MaterialCalendarDialog', 'BuilderDialogHost']) {
    assert.ok(dialogs.has(name), `${name} 必须是 @CustomDialog`);
    assert.match(dialogs.get(name).body, /controller\??:\s*CustomDialogController/, `${name} 缺 controller 成员`);
  }
});

test('C4 三处选择器弹窗改为直接实例化弹窗组件, 且不再残留 Builder 包装', () => {
  const pickers = read('entry/src/main/ets/components/DateTimePickers.ets');
  const reminder = read('entry/src/main/ets/pages/ReminderPage.ets');
  assert.match(pickers, /builder: MaterialCalendarDialog\(\{/);
  assert.match(pickers, /builder: MaterialTimePickerDialog\(\{/);
  assert.match(reminder, /builder: MaterialTimePickerDialog\(\{/);
  assert.ok(!/\b(CalendarBuilder|TimeBuilder|DailyTimeBuilder)\b/.test(stripComments(pickers + reminder)),
    '旧 Builder 包装必须删除 (this.XxxBuilder() 会在构造时被直接执行)');
});

test('C5 弹窗按名取文案的键 (titleKey/confirmKey/dismissKey) 在六语言 string.json 里齐全', () => {
  // C 修好后这些弹窗第一次真正被渲染: MaterialTimePickerDialog 经 getStringByNameSync(this.xxxKey) 取标题/按钮文案,
  // 键缺失会在 build() 里抛 BusinessError (无 try/catch)。整改前弹窗从未打开, ReminderPage 的 dismissKey 'action_cancel'
  // (鸿蒙只有 cancel) 一直潜伏, 修好 C 之后就会从「点了没反应」变成「点了闪退」。
  const LOCALES = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
  const defined = new Map(LOCALES.map((locale) => [
    locale,
    new Set(JSON.parse(read(`entry/src/main/resources/${locale}/element/string.json`)).string.map((item) => item.name))
  ]));
  const base = path.join(ROOT, ETS_ROOT);
  const used = new Map();
  for (const file of walkEts(base)) {
    const text = stripComments(fs.readFileSync(file, 'utf8'));
    // 含 @Prop titleKey: string = 'select_time' 这类默认值
    for (const m of text.matchAll(/\b(?:titleKey|confirmKey|dismissKey)\s*:\s*(?:string\s*=\s*)?'([A-Za-z0-9_]+)'/g)) {
      if (!used.has(m[1])) used.set(m[1], path.relative(base, file));
    }
  }
  for (const key of ['select_time', 'ok', 'cancel', 'reminder_pick_time', 'action_confirm', 'action_cancel']) {
    assert.ok(used.has(key), `应扫到弹窗键 ${key}, 实际 ${[...used.keys()].join(',')}`);
  }
  const missing = [];
  for (const [key, where] of used) {
    for (const locale of LOCALES) {
      if (!defined.get(locale).has(key)) missing.push(`${where}: '${key}' 缺 ${locale}`);
    }
  }
  assert.deepEqual(missing, [], '按名取文案的键必须在六语言资源里都存在, 否则弹窗 build() 抛异常');
});

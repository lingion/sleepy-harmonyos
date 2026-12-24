// 导入文件的编码识别: GBK 与 UTF-16 不能当 UTF-8 读成乱码。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const ts = require('typescript');
const ETS = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../entry/src/main/ets');

const kit = { util: { TextDecoder: { create: (encoding, options) => {
  const decoder = new TextDecoder(encoding, options);
  return { decodeToString: (bytes) => decoder.decode(bytes) };
} } } };

function load(file) {
  const compiled = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`)((specifier) => {
    if (specifier === '@kit.ArkTS') return kit;
    if (specifier === './MigrationZip') return load(path.join(ETS, 'utils/MigrationZip.ets'));
    return {};
  }, module, module.exports);
  return module.exports;
}

test('UTF-8, UTF-16 与 GBK 都读出原文, 认不出时明确报错', () => {
  const { decodeImportText, FILE_ENCODING_MESSAGE } = load(path.join(ETS, 'utils/ImportTextDecoder.ets'));
  const text = '课程名称,星期';
  const utf16 = Buffer.from(text, 'utf16le');
  const cases = [
    Buffer.from(text), Buffer.from('\ufeff' + text), Buffer.from('\ufeff' + text, 'utf16le'),
    Buffer.from('\ufeff' + text, 'utf16le').swap16(), utf16,
    Buffer.from('bfceb3ccc3fbb3c62cd0c7c6da', 'hex')
  ];
  for (const bytes of cases) assert.equal(decodeImportText(new Uint8Array(bytes)), text, bytes.toString('hex'));
  assert.throws(() => decodeImportText(new Uint8Array([0x81, 0x20, 0xff, 0xff])),
    { message: FILE_ENCODING_MESSAGE });
});

// 原生格式导入的 groupId 要与 Android UUID.nameUUIDFromBytes 一致。
import assert from 'node:assert/strict';
import nodeCrypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ETS = 'entry/src/main/ets/';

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
    if (specifier === '../utils/AppPrefs') return { prefsContextOrNull: () => null };
    if (!specifier.startsWith('.')) return {};
    return load(path.resolve(path.dirname(filename), specifier));
  };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
    requireLocal, module, module.exports);
  return module.exports;
}

function javaNameUuid(name) {
  const b = nodeCrypto.createHash('md5').update(name, 'utf8').digest();
  b[6] = (b[6] & 0x0f) | 0x30;
  b[8] = (b[8] & 0x3f) | 0x80;
  return b.toString('hex').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
}

test('名称型 UUID 与标准 MD5 版本逐字节一致, 覆盖跨分组长度和非 ASCII', () => {
  const { nameUuidV3 } = load(path.join(ROOT, ETS, 'parser/NameUuid'));
  for (const name of ['', 'a', 'x'.repeat(55), 'x'.repeat(56), 'x'.repeat(64), 'y'.repeat(200), '课表|高等数学', '课表|🎓']) {
    assert.equal(nameUuidV3(name), javaNameUuid(name), name);
  }
});

test('原生格式导入按表名和课名生成与 Android 相同的 groupId', () => {
  const { parseSchedule } = load(path.join(ROOT, ETS, 'parser/ScheduleParser'));
  const result = parseSchedule('#sleepy-v1 n=1\nT课表|2026-03-02|20|8\nCMath|1|1-2|1-16||||||', 1, '#FF0000');
  assert.equal(result.courses[0].groupId, javaNameUuid('课表|math'));
});

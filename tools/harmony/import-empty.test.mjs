// 解析结果没有任何课程时的导入处理: 直接执行 ImportSheet.ets 里的 buildPreview。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = path.resolve(import.meta.dirname, '../..');
const sheet = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/components/ImportSheet.ets'), 'utf8');
const method = sheet.slice(sheet.indexOf('async buildPreview('), sheet.indexOf('/** 取 WakeUP'));

const require = createRequire(path.join(ROOT, 'package.json'));
const ts = require(process.env.TYPESCRIPT_PATH || 'typescript');

/** 载入真实的 ScheduleParser.ets, 系统接口与应用上下文用替身 */
function loadParser() {
  const stubs = { '@kit.AbilityKit': {}, '../utils/AppPrefs': { prefsContextOrNull: () => null }, './AppPrefs': { prefsContextOrNull: () => null } };
  const cache = new Map();
  const load = (file) => {
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} };
    cache.set(file, module);
    const requireLocal = (id) => {
      if (stubs[id]) return stubs[id];
      assert.ok(id.startsWith('.'), `缺少替身: ${id}`);
      return load(`${path.resolve(path.dirname(file), id)}.ets`);
    };
    const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    }).outputText;
    vm.runInThisContext(`(function(require,module,exports){${code}\n})`, { filename: file })(requireLocal, module, module.exports);
    return module.exports;
  };
  return load(path.join(ROOT, 'entry/src/main/ets/parser/ScheduleParser.ets')).parseSchedule;
}

/** 用给定的解析结果跑一遍 buildPreview, 返回错误提示和放进预览的次数 */
async function run(result) {
  const code = ts.transpileModule(`class Sheet { ${method} }`, {
    compilerOptions: { target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const Sheet = new Function('parseSchedule', 'WakeUpShareClient', 'getContext', '$r', `${code}; return Sheet;`)(
    () => result,
    { looksLikeShareCode: () => false },
    () => ({ resourceManager: { getStringSync: (key) => key } }),
    (key) => ({ id: key, toString: () => key }),
  );
  const page = new Sheet();
  let accepted = 0;
  page.acceptPreview = async () => { accepted++; };
  await page.buildPreview('BEGIN:VCALENDAR');
  return { error: String(page.errorMsg), accepted };
}

test('没有可用事件的日历给出提示, 不进预览', async () => {
  const result = loadParser()('BEGIN:VCALENDAR\nEND:VCALENDAR', 1);
  // 日历解析结果不带节次表字段, 拦截条件必须同时覆盖缺省和 null
  assert.equal(result.courses.length, 0);
  assert.equal(result.periodTable, undefined);
  const out = await run(result);
  assert.equal(out.accepted, 0);
  assert.match(out.error, /import_no_courses/);
});

test('节次表为 null 的空结果同样拦截', async () => {
  const out = await run({ courses: [], periodTable: null });
  assert.equal(out.accepted, 0);
  assert.match(out.error, /import_no_courses/);
});

test('原生格式的空课表和纯节次表照常进预览', async () => {
  assert.equal((await run({ courses: [], periodTable: null, groupIdsAuthoritative: true })).accepted, 1);
  assert.equal((await run({ courses: [], periodTable: { nodesPerDay: 12 } })).accepted, 1);
});

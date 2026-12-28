// Stud.IP 核心 REST 抓取脚本：在沙箱里真正执行 STUDIP_FETCH_JS，不访问任何学校网站。
// 对齐安卓 tools/test-studip-fetch.js，逐条port全部场景。
// 运行：node --test tools/harmony/jw-studip-fetch.test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const root = new URL('../../', import.meta.url).pathname;
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');

const cache = new Map();
function load(relative) {
  const filename = path.resolve(root, 'entry/src/main/ets', relative);
  const file = filename.endsWith('.ets') ? filename : `${filename}.ets`;
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} };
  cache.set(file, module);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  vm.runInThisContext(`(function(require,module,exports){${code}\n})`, { filename: file })(
    (name) => load(path.resolve(path.dirname(file), name)), module, module.exports);
  return module.exports;
}

const { STUDIP_FETCH_JS } = load('jw/JwLoginFetchJs');
const script = STUDIP_FETCH_JS;

const semester = 'a'.repeat(32);
const user = 'b'.repeat(32);
const dates = { id: semester, seminars_begin: 1694390400, seminars_end: 1702252800 };

async function replay(value, metadata = dates, status = 200, finalValue = value) {
  const calls = [];
  const results = [];
  await vm.runInNewContext(script, {
    document: {
      querySelector: (selector) => {
        assert.match(selector, /select.*semester_id/);
        const selected = calls.length ? finalValue : value;
        return selected == null ? null : { value: selected };
      }
    },
    location: { search: '?semester_id=' + 'c'.repeat(32) },
    URLSearchParams,
    fetch: async (url, options) => {
      assert.equal(options.credentials, 'include');
      calls.push(url);
      const body = url.endsWith('/user') ? { user_id: user }
        : url.includes('/semester/') ? metadata
        : [{ entry: { type: 'sem' } }];
      return { ok: status === 200, status, json: async () => body };
    },
    window: { __sleepyBridge: { onWiseduResult: (text) => results.push(JSON.parse(text)) } },
    Promise, Error, Number, Object, String, JSON
  });
  assert.equal(results.length, 1);
  return { calls, result: results[0] };
}

test('正常流程：取 user、semester、schedule 三个接口并拼出 sleepyStudIp 载荷', async () => {
  const { calls, result } = await replay(semester);
  assert.equal(result.ok, true);
  assert.deepEqual(
    calls.slice().sort(),
    ['/api.php/user', `/api.php/semester/${semester}`, `/api.php/user/${user}/schedule/${semester}`].sort()
  );
  const payload = JSON.parse(result.data);
  assert.equal(payload.semesterBegin, dates.seminars_begin);
  assert.equal(payload.semesterEnd, dates.seminars_end);
  assert.equal(payload.schedule[0].entry.type, 'sem');
});

test('所选学期不是合法 32 位十六进制 id 时失败', async () => {
  assert.equal((await replay('invalid')).result.ok, false);
});

test('semester 接口缺少授课日期字段时失败', async () => {
  assert.equal((await replay(semester, {})).result.ok, false);
});

test('请求过程中用户切换了所选学期时失败（不吞旧结果）', async () => {
  assert.equal((await replay(semester, dates, 200, 'd'.repeat(32))).result.ok, false);
});

test('seminars_begin 是字符串而非数字时失败（Number.isSafeInteger 把关）', async () => {
  assert.equal((await replay(semester, { ...dates, seminars_begin: '1694390400' })).result.ok, false);
});

test('接口返回非 200 时失败', async () => {
  assert.equal((await replay(semester, dates, 401)).result.ok, false);
});

test('页面没有学期下拉框时回退到 URL 的 semester_id 查询参数', async () => {
  assert.equal((await replay(null, { ...dates, id: 'c'.repeat(32) })).result.ok, true);
});

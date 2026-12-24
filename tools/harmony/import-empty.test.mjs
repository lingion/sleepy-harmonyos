// 解析结果没有任何课程时的导入处理: 直接执行 ImportSheet.ets 里的 buildPreview。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { createRequire } from 'node:module';

const ROOT = path.resolve(import.meta.dirname, '../..');
const sheet = fs.readFileSync(path.join(ROOT, 'entry/src/main/ets/components/ImportSheet.ets'), 'utf8');
const method = sheet.slice(sheet.indexOf('async buildPreview('), sheet.indexOf('/** 取 WakeUP'));

/** 用给定的解析结果跑一遍 buildPreview, 返回错误提示和放进预览的次数 */
async function run(result) {
  const require = createRequire(path.join(ROOT, 'package.json'));
  const ts = require(process.env.TYPESCRIPT_PATH || 'typescript');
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

const empty = { courses: [], periodTable: null };

test('没有可用事件的日历给出提示, 不进预览', async () => {
  const out = await run({ ...empty });
  assert.equal(out.accepted, 0);
  assert.match(out.error, /import_no_courses/);
});

test('原生格式的空课表和纯节次表照常进预览', async () => {
  assert.equal((await run({ ...empty, groupIdsAuthoritative: true })).accepted, 1);
  assert.equal((await run({ courses: [], periodTable: { nodesPerDay: 12 } })).accepted, 1);
});

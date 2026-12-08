#!/usr/bin/env node
/**
 * 资源键门禁：所有 getStringSync('key') / getStringByNameSync('key') 字面量键，
 * 必须在全部 6 个语言目录中存在。缺键会在运行时抛异常（页面直接崩溃），
 * 编译期与 check-arkts 都发现不了。
 */
import fs from 'node:fs';
import path from 'node:path';

const LOCALES = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
const ROOT = 'entry/src/main';
const names = {};
for (const locale of LOCALES) {
  const file = `${ROOT}/resources/${locale}/element/string.json`;
  names[locale] = new Set(JSON.parse(fs.readFileSync(file, 'utf8')).string.map(x => x.name));
}

function auditResourceRefs(out, text, file, seen) {
  for (const match of text.matchAll(/\$r\('app\.string\.([A-Za-z0-9_]+)'/g)) {
    const key = match[1];
    if (seen.has(key)) continue;
    seen.add(key);
    const missing = LOCALES.filter(locale => !names[locale].has(key));
    if (missing.length > 0) out.push(`${file}: '$r(' app.string.${key}') missing in ${missing.join(',')}`);
  }
}

function walk(dir, out) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(full, out);
    else if (entry.name.endsWith('.ets')) out.push(full);
  }
  return out;
}

const literal = /getString(?:ByName)?Sync\(\s*'([A-Za-z0-9_]+)'\s*([+,)])/g;
const callLiteral = /(?:reliabilityText|getString(?:ByName)?Sync)\(\s*'([A-Za-z0-9_]+)'/g;
const problems = [];
let checked = 0;
for (const file of walk(`${ROOT}/ets`, [])) {
  const text = fs.readFileSync(file, 'utf8');
  const seen = new Set();
  auditResourceRefs(problems, text, file, seen);
  for (const match of [...text.matchAll(literal), ...text.matchAll(callLiteral)]) {
    const key = match[1];
    if (seen.has(key)) continue;
    seen.add(key);
    checked++;
    const missing = LOCALES.filter(locale => !names[locale].has(key));
    if (missing.length === 0) continue;
    // 动态拼接键（如 'day_short_' + n）：只要该前缀能覆盖到实际存在的键即视为可解析
    if (match[2] === '+' && LOCALES.every(locale => [...names[locale]].some(name => name.startsWith(key)))) continue;
    problems.push(`${file}: '${key}' missing in ${missing.join(',')}`);
  }
}

if (problems.length > 0) {
  for (const problem of problems) console.error(problem);
  console.error(`FAIL: ${problems.length} unresolved resource key reference(s)`);
  process.exit(1);
}
console.log(`PASS: ${checked} literal resource key references resolved in all ${LOCALES.length} locales`);

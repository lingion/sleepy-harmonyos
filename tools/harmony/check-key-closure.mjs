#!/usr/bin/env node
/**
 * 资源键闭包门禁 (防整类运行时缺字)
 *
 * 为什么需要: check-resource-keys.mjs 只看 getStringByNameSync('字面量') 这种
 * 直接调用点。Android 有一批键是通过「函数参数 / 变量」传进去的
 * (例: buildDailyPreviewText(day, 'reminder_preview_today_date')), 直接调用点
 * 正则扫不到。这类键一旦在鸿蒙 resources 里不存在, getStringByNameSync 运行时会
 * 抛异常, 调用方 catch 后返回空串 → 页面整块文案凭空消失, 而编译和 HAP 构建全绿。
 * 用户报的「我的页面很多设置凭空消失」就是这一类。
 *
 * 本门禁反向兜底: 收集 Android 全部资源键名 (values 及各 values-locale 目录下全部 xml 的
 * <string>/<string-array>/<plurals> name), 再扫鸿蒙全部 .ets 里的字符串字面量。
 * 任何字面量只要等于一个 Android 资源键名、而不在鸿蒙 base 资源里, 就是硬缺陷。
 * 键名是 ASCII 标识符, 不涉及 AAPT2 值转义语义, 直接解析 XML 属性安全。
 */
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const LOCALES = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];
const ROOT = 'entry/src/main';
const ANDROID_ROOT = process.env.SLEEPY_ANDROID_ROOT || '/Users/lingion_k/sleepy';
const REVISION = process.env.SLEEPY_ANDROID_REVISION
  || execFileSync('git', ['-C', ANDROID_ROOT, 'rev-parse', 'github/main'], { encoding: 'utf8' }).trim();

// ── Android 键名集合 ────────────────────────────────────────────
const androidFiles = execFileSync('git', ['-C', ANDROID_ROOT, 'ls-tree', '-r', '--name-only', REVISION,
  '--', 'app/src/main/res'], { encoding: 'utf8' }).split('\n').filter(f =>
  /^app\/src\/main\/res\/values[^/]*\/.*\.xml$/.test(f));
const androidKeys = new Set();
for (const file of androidFiles) {
  const xml = execFileSync('git', ['-C', ANDROID_ROOT, 'show', `${REVISION}:${file}`], { encoding: 'utf8' });
  for (const m of xml.matchAll(/<(?:string|string-array|plurals)\s+[^>]*name="([A-Za-z][A-Za-z0-9_]{2,})"/g)) {
    androidKeys.add(m[1]);
  }
}

// ── 鸿蒙已定义键集合 ────────────────────────────────────────────
const defined = { string: {}, strarray: {}, plural: {} };
for (const locale of LOCALES) {
  for (const type of ['string', 'strarray', 'plural']) {
    const file = `${ROOT}/resources/${locale}/element/${type}.json`;
    const items = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8'))[type] : [];
    defined[type][locale] = new Set(items.map(item => item.name));
  }
}
// 任一语言目录定义过即算「有键」; 但 string 类型还要求 6 语言齐全 —— 缺一个语言
// 会让该语言在运行时抛异常, 同样表现为文案凭空消失。
const unionOf = type => new Set(LOCALES.flatMap(locale => [...defined[type][locale]]));
const seenType = { string: unionOf('string'), strarray: unionOf('strarray'), plural: unionOf('plural') };

function walk(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(full, out);
    else if (entry.name.endsWith('.ets')) out.push(full);
  }
  return out;
}

// 键形状字面量: 小写开头, 至少一个下划线, 全 ASCII
const literal = /['"]([a-z][a-z0-9]*(?:_[a-z0-9]+)+)['"]/g;
const problems = [];
let scanned = 0;
for (const file of walk(`${ROOT}/ets`)) {
  const text = fs.readFileSync(file, 'utf8');
  const lines = text.split('\n');
  for (let index = 0; index < lines.length; index++) {
    const line = lines[index];
    const trimmed = line.trim();
    if (trimmed.startsWith('*') || trimmed.startsWith('//') || trimmed.startsWith('/*')) continue;
    for (const match of line.matchAll(literal)) {
      const key = match[1];
      scanned++;
      if (!androidKeys.has(key)) continue;   // 不是 Android 资源键 → 不判
      const type = seenType.plural.has(key) ? 'plural'
        : (seenType.strarray.has(key) ? 'strarray' : 'string');
      if (seenType[type].has(key)) {
        // 键存在, 但语言目录必须齐全, 否则该语言运行时抛异常
        const missing = LOCALES.filter(locale => !defined[type][locale].has(key));
        if (missing.length > 0) {
          problems.push(`${file}:${index + 1}: '${key}' (${type}) defined but missing in ${missing.join(',')}`);
        }
        continue;
      }
      // day_short_ / section_ 这类前缀拼接: 只要前缀能命中真实键即放行
      if (line.includes('+')) {
        const hit = [...defined.string.base].some(name => name.startsWith(key) && name !== key);
        if (hit) continue;
      }
      problems.push(`${file}:${index + 1}: references Android key '${key}' which is not defined in harmony resources`);
    }
  }
}

if (problems.length > 0) {
  for (const problem of [...new Set(problems)]) console.error(problem);
  console.error(`FAIL: ${new Set(problems).size} Android-key reference(s) missing from harmony resources`);
  process.exit(1);
}
console.log(`PASS: Android baseline ${REVISION.slice(0, 9)} keys cross-checked against harmony resources; ${scanned} key-shaped literals clean, ${seenType.string.size} string + ${seenType.strarray.size} strarray + ${seenType.plural.size} plural defined`);

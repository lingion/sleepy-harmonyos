import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

const harmonyRoot = '/Users/lingion_k/Desktop/harmonyos/Sleepy';
const androidRoot = '/Users/lingion_k/sleepy';
const source = relative => fs.readFileSync(`${harmonyRoot}/entry/src/main/ets/${relative}`, 'utf8');
function load(relative, imports = {}) {
  const javascript = ts.transpileModule(source(relative), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const exports = {};
  vm.runInNewContext(javascript, {
    exports, require: name => {
      assert.ok(name in imports, `Unexpected runtime dependency ${name}`);
      return imports[name];
    }, console
  });
  return exports;
}

const urlAdapter = { url: { URL: { parseURL(value) {
  const parsed = new URL(value);
  return { toString: () => parsed.toString() };
} } } };
const proto = load('jw/JwProtocol.ets').JwProtocol;
const vpn = load('jw/ClassicEamsWebVpn.ets', {
  '@kit.ArkTS': urlAdapter,
  './JwSchoolInfo': {},
  './JwProtocol': { JwProtocol: proto }
}).ClassicEamsWebVpn;

const kotlin = fs.readFileSync(`${androidRoot}/app/src/main/java/com/lingion/sleepy/data/jw/JwProtocol.kt`, 'utf8');
const constants = {};
for (const match of kotlin.matchAll(/const val (TYPE_\w+) = "([^"]*)"/g)) constants[match[1]] = match[2];
const constantValues = Object.values(constants);
assert.equal(constantValues.length, 185);
for (const [name, value] of Object.entries(constants)) assert.equal(proto[name], value, name);

function kotlinBranches(functionName, endMarker) {
  const start = kotlin.indexOf(`fun ${functionName}(`);
  const body = kotlin.slice(start, kotlin.indexOf(endMarker, start));
  const branches = [];
  let pending = [];
  for (const line of body.split('\n')) {
    const trimmed = line.trim();
    const names = [...trimmed.matchAll(/\bTYPE_\w+\b/g)].map(match => match[0]);
    const arrow = trimmed.indexOf('->');
    if (names.length && arrow >= 0) {
      const rhs = trimmed.slice(arrow + 2).trim();
      const literal = rhs.match(/^"([^"]*)"$/);
      for (const name of names) pending.push(constants[name]);
      branches.push({ keys: pending, value: literal ? literal[1] : (rhs.startsWith('else') || functionName === 'displayName' && rhs.startsWith('type') ? null : rhs.replace(/"/g, '')) });
      pending = [];
    } else if (names.length) {
      for (const name of names) pending.push(constants[name]);
    }
  }
  return branches;
}
function firstMatch(branches, key, fallback) {
  for (const branch of branches) if (branch.keys.includes(key)) return branch.value ?? fallback;
  return fallback;
}
const displayBranches = kotlinBranches('displayName', 'fun category(');
const categoryBranches = kotlinBranches('category', '\n}');
const probes = [...constantValues, 'qz_new', '', 'unknown_type', 'QZ', 'shuwei_m '];
let displayDiffs = 0;
let categoryDiffs = 0;
for (const key of probes) {
  const expectedDisplay = firstMatch(displayBranches, key, key);
  const actualDisplay = proto.displayName(key);
  if (expectedDisplay !== actualDisplay) { displayDiffs++; console.log(`displayName diff ${JSON.stringify(key)}: A=${expectedDisplay} H=${actualDisplay}`); }
  const expectedCategory = firstMatch(categoryBranches, key, 'other');
  const actualCategory = proto.category(key);
  if (expectedCategory !== actualCategory) { categoryDiffs++; console.log(`category diff ${JSON.stringify(key)}: A=${expectedCategory} H=${actualCategory}`); }
}
assert.equal(proto.displayName(null), '');
assert.equal(proto.displayName(''), '');
assert.equal(proto.category(null), 'other');
assert.equal(proto.category(''), 'other');
assert.equal(displayDiffs, 0);
assert.equal(categoryDiffs, 0);
console.log(`displayName/category parity OK over ${probes.length} probes (185 constants + edge cases)`);

const school = (overrides) => Object.assign({ type: proto.TYPE_CLASSIC_EAMS, enableFetch: true, url: 'https://webvpn.nbcc.edu.cn/' }, overrides);
const hostCases = [
  ['https://webvpn.nbcc.edu.cn/portal/index.html', true],
  ['https://webvpn.nbcc.edu.cn:443/portal/index.html', true],
  ['https://WEBVPN.NBCC.EDU.CN:8443/x', true],
  ['https://user@webvpn.nbcc.edu.cn:8443/x', true],
  ['https://jwgl.webvpn.nbcc.cn/jwglxt/', false],
  ['ftp://webvpn.nbcc.edu.cn/', false],
  ['not a url', false],
  ['https://webvpn.nbcc.edu.cn.evil.com/', false],
];
for (const [target, expected] of hostCases) {
  assert.equal(vpn.initialDesktopUa(school({ url: target })), expected, target);
}
assert.equal(vpn.initialDesktopUa(school({ enableFetch: false })), false);
assert.equal(vpn.initialDesktopUa(school({ type: proto.TYPE_ZF })), false);
console.log(`initialDesktopUa/hostOf port parity OK over ${hostCases.length + 2} cases`);
console.log('ALL FIX VERIFICATIONS PASS');

import fs from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const androidRoot = process.env.SLEEPY_ANDROID_ROOT || '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', androidRoot, 'rev-parse', process.env.SLEEPY_ANDROID_REVISION || 'github/main'], { encoding: 'utf8' }).trim();
const harmonyRoot = fileURLToPath(new URL('../../entry/src/main/ets', import.meta.url));
const androidSource = file => execFileSync('git', ['-C', androidRoot, 'show',
  `${revision}:app/src/main/java/com/lingion/sleepy/ui/screen/imports/${file}.kt`], { encoding: 'utf8' });

function kotlinRaw(text, name) {
  const marker = new RegExp(`const val ${name} =\\s*"""`);
  const match = marker.exec(text);
  if (!match) {
    const concat = new RegExp(`const val ${name} =\\s*\\n`).exec(text);
    if (!concat) return null;
    let cursor = concat.index + concat[0].length;
    let value = '';
    while (true) {
      const rest = text.slice(cursor);
      const indent = /^[ \t]*/.exec(rest)[0];
      if (!rest.startsWith(indent + '"')) break;
      let position = indent.length + 1;
      while (position < rest.length) {
        if (rest[position] === '\\') { position += 2; continue; }
        if (rest[position] === '"') break;
        position++;
      }
      const lineMatch = [rest.slice(0, position + 1), rest.slice(indent.length, position + 1)];
      value += JSON.parse(lineMatch[1]);
      cursor += position + 1;
      const tail = /^[ \t]*(\+)?/.exec(text.slice(cursor));
      cursor += tail[0].length;
      if (!tail[1]) break;
      const newline = /^\r?\n/.exec(text.slice(cursor));
      if (!newline) break;
      cursor += newline[0].length;
    }
    return value.length ? value : null;
  }
  const start = match.index + match[0].length;
  const end = text.indexOf('"""', start);
  let body = text.slice(start, end);
  const trailing = body.match(/\n[ \t]*$/);
  if (trailing) body = body.slice(0, body.length - trailing[0].length);
  return body.replace(/\$\{([^}]*)\}/g, '@@INTERP:$1@@');
}
function tsConst(relative, name) {
  const filename = `${harmonyRoot}/${relative}`;
  const sourceFile = ts.createSourceFile(filename, fs.readFileSync(filename, 'utf8'), ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
  let initializer = null;
  const visit = node => {
    if (ts.isVariableDeclaration(node) && node.name.getText(sourceFile) === name && node.initializer) {
      initializer = node.initializer.getText(sourceFile);
    }
    ts.forEachChild(node, visit);
  };
  visit(sourceFile);
  if (initializer === null) return null;
  const javascript = ts.transpileModule(`const __value = ${initializer};`, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.None }
  }).outputText;
  const sandbox = { __value: null };
  vm.runInNewContext(javascript + ';this.__value = __value;', sandbox);
  return sandbox.__value;
}

const loginKt = androidSource('JwWebViewLoginScreen');
const pairs = [];
for (const name of ['WISEDU_FETCH_JS','NUIT_FETCH_JS','KUST_FETCH_JS','NEU_FETCH_JS','YETHAN_FETCH_JS','CQU_FETCH_JS','CHAOXING_FETCH_JS','QZ_APP_FETCH_JS','BOYA_PP_FETCH_JS','WHUT_FETCH_JS','EAMS5_FETCH_JS','CLASSIC_EAMS_FETCH_JS','BJTU_FETCH_JS']) {
  pairs.push([name, kotlinRaw(loginKt, name), tsConst('jw/JwLoginFetchJs.ets', name)]);
}
pairs.push(['CAPTURE_FRAMES_JS_TEMPLATE', kotlinRaw(loginKt, 'CAPTURE_FRAMES_JS_TEMPLATE'), tsConst('jw/JwFrameCaptureJs.ets', 'CAPTURE_FRAMES_JS')]);
pairs.push(['DESKTOP_VIEWPORT_JS', kotlinRaw(loginKt, 'DESKTOP_VIEWPORT_JS'), tsConst('pages/imports/JwWebViewLoginScreen.ets', 'DESKTOP_VIEWPORT_JS')]);
for (const [file, names] of [['JwCfNewFetchJs', ['CF_NEW_FETCH_JS']], ['JwZfNewFetchJs', ['ZF_NEW_FETCH_JS']]]) {
  const kt = androidSource(file);
  for (const name of names) pairs.push([name, kotlinRaw(kt, name), tsConst(`jw/${file}.ets`, name)]);
}
{
  const ahuKt = androidSource('JwAhuCapture');
  pairs.push(['AHU_FETCH_JS', kotlinRaw(ahuKt, 'FETCH_JS'), tsConst('jw/JwAhuCapture.ets', 'FETCH_JS')]);
  const thuKt = androidSource('JwThuSemesterCapture');
  pairs.push(['LIVE_HTML_JS', kotlinRaw(thuKt, 'LIVE_HTML_JS'), tsConst('jw/JwThuSemesterCapture.ets', 'LIVE_HTML_JS')]);
  const seuInline = /"""(var selected = document\.querySelector\('#dqxnxq2'\);[\s\S]*?)"""/.exec(loginKt);
  pairs.push(['SEU_WISEDU_PATCH', seuInline ? seuInline[1] : null, tsConst('jw/JwLoginFetchJs.ets', 'SEU_WISEDU_PATCH')]);
  for (const name of ['DOM_INVENTORY_JS','STORAGE_JS','LINKS_JS','DIAGNOSTIC_NETWORK_INSTALL_JS','DIAGNOSTIC_NETWORK_SNAPSHOT_JS','DIAGNOSTIC_NETWORK_EXPORT_JS','RESOURCE_REPLAY_JS']) {
    pairs.push([name, kotlinRaw(loginKt, name), tsConst('jw/JwDiagnosticJs.ets', name)]);
  }
}

let failures = 0;
for (const [name, android, harmony] of pairs) {
  if (android === null) { console.log(`${name}: ANDROID SOURCE NOT FOUND`); failures++; continue; }
  if (harmony === null || harmony === undefined) { console.log(`${name}: HARMONY MISSING`); failures++; continue; }
  if (android === harmony) { console.log(`${name}: IDENTICAL (${android.length} chars)`); continue; }
  failures++;
  let index = 0;
  while (index < Math.min(android.length, harmony.length) && android[index] === harmony[index]) index++;
  const line = android.slice(0, index).split('\n').length;
  console.log(`${name}: DIFF at char ${index} (A line ${line}), lenA=${android.length} lenH=${harmony.length}`);
  console.log(`  A: ${JSON.stringify(android.slice(Math.max(0, index - 60), index + 80))}`);
  console.log(`  H: ${JSON.stringify(harmony.slice(Math.max(0, index - 60), index + 80))}`);
}
console.log(failures === 0 ? `ALL ${pairs.length} FETCH JS TEMPLATES IDENTICAL to Android ${revision.slice(0, 9)}` : `${failures} template diffs`);
process.exitCode = failures === 0 ? 0 : 1;

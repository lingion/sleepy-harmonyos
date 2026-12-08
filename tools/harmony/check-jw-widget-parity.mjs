import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { execFileSync } from 'node:child_process';
import ts from 'typescript';

const root = process.cwd();
const androidRoot = process.env.SLEEPY_ANDROID_ROOT || '/Users/lingion_k/sleepy';
const revision = process.env.SLEEPY_ANDROID_REVISION || execFileSync('git', ['-C', androidRoot, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
const source = relative => fs.readFileSync(path.join(root, relative), 'utf8');
const android = relative => execFileSync('git', ['-C', androidRoot, 'show', `${revision}:app/src/main/${relative}`], {
  encoding: 'utf8', maxBuffer: 16 * 1024 * 1024
});
const cache = new Map();
function load(relative) {
  const filename = path.resolve(root, relative);
  if (cache.has(filename)) return cache.get(filename).exports;
  const module = { exports: {} };
  cache.set(filename, module);
  const compiled = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const requireLocal = specifier => {
    assert.ok(specifier.startsWith('.'), `Native dependency cannot run in Node: ${specifier}`);
    return load(path.resolve(path.dirname(filename), `${specifier}.ets`));
  };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(requireLocal, module, module.exports);
  return module.exports;
}

for (const filename of ['schools.json', 'school_cities.json']) {
  assert.deepEqual(JSON.parse(source(`entry/src/main/resources/rawfile/${filename}`)), JSON.parse(android(`assets/${filename}`)), filename);
}
const constants = text => Object.fromEntries([...text.matchAll(/\b(TYPE_\w+)(?::\s*string)?\s*=\s*"([^"]*)"/g)]
  .map(match => [match[1], match[2]]));
assert.deepEqual(constants(source('entry/src/main/ets/jw/JwProtocol.ets')),
  constants(android('java/com/lingion/sleepy/data/jw/JwProtocol.kt')));

const { shouldUseZfNewFetch, scopeJwFetchScript } = load('entry/src/main/ets/jw/JwFetchRouting.ets');
const vectors = [
  ['zf_new', '', true], ['', '/JWGLXT/index', true], ['', '/KBCX/index', true],
  ['', '/http/7f3a9c/index', true], ['qz_ieas', '/http/7f3a9c/kbcx/index', false],
  ['zf_new', '/IEAS2.1/kbcx/index', false], ['zf', '/xskbcx.aspx', false],
  ['zf', '/jsxsd/xskb/xskb_list.do', false], ['zf', '/jwapp/index', false]
];
for (const [type, url, expected] of vectors) assert.equal(shouldUseZfNewFetch(type, url), expected, url);
const deliveries = [];
vm.runInNewContext(scopeJwFetchScript('window.__sleepyBridge.onWiseduResult("[]");', 'capture-1'), {
  window: { __sleepyBridge: { onWiseduResult: payload => deliveries.push(JSON.parse(payload)) } }
});
assert.equal(deliveries[0].ok, false);
assert.equal(deliveries[0].captureId, 'capture-1');

const { widgetVariantByKey, widgetFormNameForKey } = load('entry/src/main/ets/widgets/WidgetVariants.ets');
const forms = JSON.parse(source('entry/src/main/resources/base/profile/form_config.json')).forms;
const variants = [...android('java/com/lingion/sleepy/widget/WidgetVariantInfo.kt')
  .matchAll(/WidgetVariantInfo\(\w+::class.java,\s+R.string.(\w+),\s+R.drawable.(\w+)/g)];
assert.equal(forms.length, variants.length);
for (const [index, form] of forms.entries()) {
  const dimension = form.defaultDimension === '2*2' ? '22' : form.defaultDimension === '2*4' ? '42' : '44';
  const variant = widgetVariantByKey(form.name, dimension);
  assert.notEqual(variant.key, '', form.name);
  assert.equal(widgetFormNameForKey(variant.key), form.name);
  assert.equal(variant.labelKey, variants[index][1]);
  assert.ok(fs.existsSync(path.join(root, 'entry/src/main', form.src)));
  assert.ok(fs.existsSync(path.join(root, 'entry/src/main/resources/base/media', `${variants[index][2]}.png`)));
}
const edit = source('entry/src/main/ets/pages/WidgetEditPage.ets');
assert.ok(edit.includes("this.BindingRow($r('app.string.widget_edit_default_label'), null)"));
assert.ok(edit.includes('this.BindingRow(table.name, table.id'));
// Android 现势 WidgetEditScheduleSection 用共享 DisplayModeOption：选中主色文字 + Check 20
const opt = source('entry/src/main/ets/components/SettingsCards.ets');
assert.ok(opt.includes('export struct DisplayModeOption'));
assert.ok(opt.includes('this.selected ? colors(this.isDark).primary : colors(this.isDark).onSurface'));
assert.ok(opt.includes("Image($r('app.media.ic_check'))"));
assert.ok(opt.includes('.accessibilitySelected(this.selected)'));
console.log(`PASS: Android ${revision.slice(0, 9)} school catalogs, protocol constants, ${vectors.length} fetch cases, invalid bridge envelope, ${forms.length} widget variants and binding selection`);

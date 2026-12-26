import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { execFileSync } from 'node:child_process';
import ts from 'typescript';

const root = process.cwd();
const androidRoot = process.env.SLEEPY_ANDROID_ROOT || '/Users/lingion_k/sleepy';
const revision = execFileSync('git', ['-C', androidRoot, 'rev-parse', process.env.SLEEPY_ANDROID_REVISION || 'github/main'], { encoding: 'utf8' }).trim();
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
const settingsLayoutAndroid = android('java/com/lingion/sleepy/ui/component/SettingsLayout.kt');
const settingsCardsAndroid = android('java/com/lingion/sleepy/ui/component/SettingsCards.kt');
assert.ok(settingsLayoutAndroid.includes('LocalMaterialOptionRowInset provides SettingsLayout.cardInset'));
assert.match(settingsCardsAndroid, /\.heightIn\(min = SettingsLayout\.minRowHeight\)\s*\.padding\(horizontal = LocalMaterialOptionRowInset\.current\),/);
assert.match(settingsCardsAndroid, /Column\(modifier = Modifier\.weight\(1f\)\.padding\(vertical = SettingsLayout\.rowInset\)/);
const settingsLayoutHarmony = source('entry/src/main/ets/components/SettingsLayout.ets');
const settingsCardsHarmony = source('entry/src/main/ets/components/SettingsCards.ets');
assert.ok(settingsLayoutHarmony.includes("@Provide({allowOverride: 'settingsMaterialOptionRowInset'}) materialOptionRowInset: number = SettingsLayout.cardInset"));
assert.ok(settingsCardsHarmony.includes("@Consume('settingsMaterialOptionRowInset') materialOptionRowInset: number = 0"));
assert.ok(settingsCardsHarmony.includes('.padding({ left: this.horizontalInset(), right: this.horizontalInset() })'));
assert.match(settingsCardsHarmony, /\.layoutWeight\(1\)\s*\.padding\(\{ top: SettingsLayout\.rowInset, bottom: SettingsLayout\.rowInset \}\)/);
assert.ok(settingsCardsHarmony.includes('return this.rowInset >= 0 ? this.rowInset : this.materialOptionRowInset;'));
const variants = [...android('java/com/lingion/sleepy/widget/WidgetVariantInfo.kt')
  .matchAll(/WidgetVariantInfo\(\w+::class.java,\s+R.string.(\w+),\s+R.drawable.(\w+),\s*(\w+),\s*(\w+)\)/g)];
const androidDimensions = { S_W: 110, S_H: 110, M_W: 300, M_H: 160, L_W: 300, L_H: 250 };
assert.equal(forms.length, variants.length);
for (const [index, form] of forms.entries()) {
  const dimension = form.defaultDimension === '2*2' ? '22' : form.defaultDimension === '2*4' ? '42' : '44';
  const variant = widgetVariantByKey(form.name, dimension);
  assert.notEqual(variant.key, '', form.name);
  assert.equal(widgetFormNameForKey(variant.key), form.name);
  assert.equal(variant.labelKey, variants[index][1]);
  assert.deepEqual(form.supportDimensions, [form.defaultDimension], form.name);
  assert.equal(form.description, `$string:${variants[index][1]}`, form.name);
  // Android receiver android:label 与 appwidget-provider android:description 同键 —
  // 鸿蒙 displayName(卡片名) / description(卡片说明) 必须都指向该键
  assert.equal(form.displayName, `$string:${variants[index][1]}`, form.name);
  assert.equal(form.uiSyntax, 'arkts', form.name);
  // 静态卡片不响应 onClick/postCardAction; Android 卡面可点, 必须是动态卡
  assert.equal(form.isDynamic, true, form.name);
  assert.equal(form.updateEnabled, true, form.name);
  assert.equal(form.updateDuration, 1, form.name);
  // Android updatePeriodMillis=0 + WorkManager 15min 兜底 → 鸿蒙只用 updateDuration,
  // 不得声明 scheduledUpdateTime(同时配置时系统改按固定时刻刷新, 压掉周期刷新)
  assert.equal(form.scheduledUpdateTime, undefined, form.name);
  assert.equal(form.multiScheduledUpdateTime, undefined, form.name);
  // android:previewImage 逐一对应 — 卡片库预览图与 Android 同名同尺寸
  assert.deepEqual(form.previewImages, [`$media:${variants[index][2]}`], form.name);
  assert.ok(fs.existsSync(path.join(root, 'entry/src/main', form.src)));
  assert.ok(fs.existsSync(path.join(root, 'entry/src/main/resources/base/media', `${variants[index][2]}.png`)));
}
const gallery = source('entry/src/main/ets/pages/WidgetGalleryPage.ets');
for (const [index, variant] of variants.entries()) {
  const expected = `new GalleryVariant('${widgetVariantByKey(forms[index].name, forms[index].defaultDimension === '2*2' ? '22' : forms[index].defaultDimension === '2*4' ? '42' : '44').key}', $r('app.string.${variant[1]}'), $r('app.media.${variant[2]}'), ${androidDimensions[variant[3]]}, ${androidDimensions[variant[4]]})`;
  assert.ok(gallery.includes(expected), `gallery size or preview drift: ${variant[1]}`);
}
const edit = source('entry/src/main/ets/pages/WidgetEditPage.ets');
assert.ok(edit.includes("this.BindingRow($r('app.string.widget_edit_default_label'), null)"));
assert.ok(edit.includes('this.BindingRow(table.name, table.id'));
assert.ok(edit.includes("this.formName === 'WeekListSmallWidgetCard' || this.formName === 'WeekViewSmallWidgetCard'"));
assert.ok(edit.includes("this.formName === 'WeekGridWideWidgetCard' || this.formName === 'WeekGridWideHWidgetCard'"));
assert.ok(edit.includes("if (this.formName === 'WeekGridWideHWidgetCard')"));
assert.ok(edit.includes('if (!this.isGridFamily())'));
const scheduleWidget = source('entry/src/main/ets/widgets/ScheduleWidget.ets')
  + source('entry/src/main/ets/widgets/WidgetPublisher.ets');
assert.ok(scheduleWidget.includes('removeWidgetInstancePrefs(this.context, formId)'));
assert.ok(scheduleWidget.includes('removeTodayNav(this.context, formId)'));
assert.ok(scheduleWidget.includes('payload.showDate = AppPrefs.isShowDate(context) ? 1 : 0'));
assert.ok(scheduleWidget.includes('payload.todayRowsJson = JSON.stringify(todayRows)'));
// Android 现势 WidgetEditScheduleSection 用共享 DisplayModeOption：选中主色文字 + Check 20
const opt = source('entry/src/main/ets/components/SettingsCards.ets');
assert.ok(opt.includes('export struct DisplayModeOption'));
assert.ok(opt.includes('this.selected ? colors(this.isDark).primary : colors(this.isDark).onSurface'));
assert.ok(opt.includes("Image($r('app.media.ic_check'))"));
assert.ok(opt.includes('.accessibilitySelected(this.selected)'));
console.log(`PASS: Android ${revision.slice(0, 9)} school catalogs, protocol constants, ${vectors.length} fetch cases, invalid bridge envelope, ${forms.length} widget variants and binding selection`);

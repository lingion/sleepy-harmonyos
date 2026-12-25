// 小组件外观 v1.1.0 对齐契约 (2026-12-12 widget-appearance 波次)。
// Android 真源证据 (worktree /tmp/parity/android-main @ b356e2349):
//   widget/TodayWidgetAppearance.kt:6-13(data class)/16-70(Core)/72-127(Store);
//   widget/WidgetBitmapRenderers.kt:87-131(resolveTodayScheme)/158-180(drawCourse marker/fillAlpha)
//     /516+534-547(Today sepColor+栏间竖线)/528+553(13sp/10sp)/1507-1534(TwoDay 10sp/9sp+sepColor)
//     /1549-1551(列分隔 0x20)/1003-1040(WeekList 胶囊 153/255, 无 marker/fillAlpha/minimal);
//   widget/WeekGridWidgetProvider.kt:470-480(网格 alpha 200/120, 不吃 courseFillAlpha);
//   widget/TodayWidget.kt:274-285(bottomBarWideFits v110)/149-172(toggleNearestBusyDay);
//   widget/TwoDayWidget.kt:153-181(computeTwoDayWindowInputs, footerH=showCapsule?20:0);
//   widget/WidgetEditViewModel.kt(wseg13 +105-146): setAppearance/addCustomBackgroundColor
//     (opacity==0→85)/removeCustomBackgroundColor(当前底色==被删色→null);
//   ui/screen/widget/WidgetEditScreen.kt buildList(v110-edit.diff:44-54): 预览置顶不变量
//     WideGrid → Appearance → Schedule → Alias → Compact → Scroll;
//   ui/screen/widget/WidgetEditWideGridSection.kt:57-63(frames 守卫)/101(message takeIf);
//   ui/screen/widget/WidgetEditAppearanceSection.kt(503行)/WidgetAppearancePreview.kt(114行);
//   14 新键真值: /tmp/parity/v110-strings-delta.json (AAPT2 解码, 6语言)。
// 红绿验证: SLEEPY_APPEARANCE_ROOT 指向 HEAD 快照树时本文件红 (HEAD 无外观模块/键/分区),
// 工作树绿。装载器写法参照 widget-reminder-domain-parity.test.mjs。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const harmonyRoot = new URL('../../', import.meta.url);
const ROOT = (process.env.SLEEPY_APPEARANCE_ROOT ?? harmonyRoot.pathname).replace(/\/$/, '');
const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const harmony = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const harmonyExists = (p) => fs.existsSync(path.join(ROOT, p));

// 状态管理 V2 装饰器只在 ArkUI 运行时存在, 这里用不改行为的替身
globalThis.ObservedV2 ??= (target) => target;
globalThis.Trace ??= () => {};

// ── 装载器: 业务模块走真实源码, @kit/@ohos 原生面走显式替身 ──
function makeLoader(nativeStubs) {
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
      if (Object.prototype.hasOwnProperty.call(nativeStubs, specifier)) return nativeStubs[specifier];
      assert.ok(specifier.startsWith('.'), `Native dependency without stub: ${specifier} (from ${filename})`);
      return load(path.resolve(path.dirname(filename), specifier));
    };
    vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`, { filename })(
      requireLocal, module, module.exports);
    return module.exports;
  }
  return (relative) => load(path.resolve(ROOT, relative));
}

function makePreferences() {
  const files = new Map();
  return {
    getPreferencesSync(_context, options) {
      if (!files.has(options.name)) files.set(options.name, new Map());
      const map = files.get(options.name);
      return {
        getSync: (key, fallback) => (map.has(key) ? map.get(key) : fallback),
        putSync: (key, value) => { map.set(key, value); },
        hasSync: (key) => map.has(key),
        getAllSync: () => Object.fromEntries(map),
        flush: async () => {},
        deleteSync: (key) => { map.delete(key); },
        on: () => {},
        off: () => {},
      };
    },
    __set(name, key, value) {
      if (!files.has(name)) files.set(name, new Map());
      files.get(name).set(key, value);
    },
    __map(name) {
      if (!files.has(name)) files.set(name, new Map());
      return files.get(name);
    },
  };
}

function makeNativeStubs(prefs) {
  return {
    '@kit.ArkData': { preferences: prefs },
    '@kit.AbilityKit': {},
    '@kit.BasicServicesKit': { deviceInfo: { sdkApiVersion: 21 } },
    '@ohos.app.ability.abilityDelegatorRegistry': {
      __esModule: true,
      default: {
        getAbilityDelegator: () => ({
          startAbility: async () => {},
          getAppContext: () => ({ resourceManager: { getStringByNameSync: () => '' } }),
        }),
        getArguments: () => ({}),
      },
    },
    '@kit.NetworkKit': { http: {} },
    '@kit.CalendarKit': { calendarManager: {} },
    '@kit.FormKit': { formProvider: {}, formBindingData: {}, formInfo: {} },
    '@kit.PerformanceAnalysisKit': { hilog: { info() {}, warn() {}, error() {} } },
    '@kit.CryptoArchitectureKit': { cryptoFramework: {} },
    '@kit.ArkTS': { util: {} },
    '@ohos.reminderAgentManager': { __esModule: true, default: {} },
  };
}

// ArkUI 全局替身 — 模块顶层/静态初始化可能触碰 (Theme/AppPrefs 广播键)
if (typeof globalThis.AppStorage === 'undefined') {
  const store = new Map();
  globalThis.AppStorage = {
    setOrCreate: (k, v) => { store.set(k, v); return true; },
    get: (k) => store.get(k),
    delete: (k) => store.delete(k),
    has: (k) => store.has(k),
  };
}

function loadAppearanceModule() {
  const prefs = makePreferences();
  const load = makeLoader(makeNativeStubs(prefs));
  const mod = load('entry/src/main/ets/widgets/TodayWidgetAppearance.ets');
  const widgetData = load('entry/src/main/ets/widgets/WidgetData.ets');
  const scheduleData = load('entry/src/main/ets/model/ScheduleData.ets');
  return { mod, widgetData, scheduleData, prefs, load };
}

// ═══════════ 1. 数据类默认值 + backgroundAlpha ═══════════

test('TodayWidgetAppearance defaults 100/false/true/null and backgroundAlpha=(255*opacity+50)/100', () => {
  const { mod } = loadAppearanceModule();
  const a = new mod.TodayWidgetAppearance();
  assert.equal(a.opacity, 100);
  assert.equal(a.courseColorMarker, false);
  assert.equal(a.showRemainingCourseCapsule, true);
  assert.equal(a.backgroundColorHex, null);
  // Kotlin TodayWidgetAppearance.kt:12 — (255*opacity.coerceIn(0,100)+50)/100
  assert.equal(mod.appearanceBackgroundAlpha(0), 0);
  assert.equal(mod.appearanceBackgroundAlpha(100), 255);
  assert.equal(mod.appearanceBackgroundAlpha(50), 128);
  assert.equal(mod.appearanceBackgroundAlpha(1), 3);
  assert.equal(mod.appearanceBackgroundAlpha(-5), 0);
  assert.equal(mod.appearanceBackgroundAlpha(150), 255);
});

// ═══════════ 2. Core 纯函数 (TodayWidgetAppearance.kt:16-70) ═══════════

test('Core.parseHexRgb accepts #RRGGBB/#AARRGGBB with trim+case, forces opaque, rejects invalid', () => {
  const { mod } = loadAppearanceModule();
  const Core = mod.TodayWidgetAppearanceCore;
  assert.equal(Core.parseHexRgb('#ff6750a4'), 0xFF6750A4);
  assert.equal(Core.parseHexRgb('#FF6750A4'), 0xFF6750A4);
  assert.equal(Core.parseHexRgb('#806750A4'), 0xFF6750A4); // alpha 位被剥掉
  assert.equal(Core.parseHexRgb('  #E3EDF7  '), 0xFFE3EDF7);
  assert.equal(Core.parseHexRgb(null), null);
  assert.equal(Core.parseHexRgb(''), null);
  assert.equal(Core.parseHexRgb('ff6750a4'), null);
  assert.equal(Core.parseHexRgb('#GGGGGG'), null);
  assert.equal(Core.parseHexRgb('#FFF'), null);
  assert.equal(Core.parseHexRgb('#FFFFFFFFF'), null);
});

test('Core.formatRgbHex/normalizeHex produce uppercase #RRGGBB', () => {
  const { mod } = loadAppearanceModule();
  const Core = mod.TodayWidgetAppearanceCore;
  assert.equal(Core.formatRgbHex(0xFF6750A4), '#6750A4');
  assert.equal(Core.formatRgbHex(0x00000001), '#000001');
  assert.equal(Core.formatRgbHex(0), '#000000');
  assert.equal(Core.normalizeHex('#80e3edf7'), '#E3EDF7');
  assert.equal(Core.normalizeHex('#262a30'), '#262A30');
  assert.equal(Core.normalizeHex('bad'), null);
  assert.equal(Core.normalizeHex(null), null);
});

test('Core.blendRgb interpolates with clamped ratio and opaque output (Kotlin roundToInt)', () => {
  const { mod } = loadAppearanceModule();
  const Core = mod.TodayWidgetAppearanceCore;
  assert.equal(Core.blendRgb(0xFF000000, 0xFFFFFFFF, 0), 0xFF000000);
  assert.equal(Core.blendRgb(0xFF000000, 0xFFFFFFFF, 1), 0xFFFFFFFF);
  assert.equal(Core.blendRgb(0xFF000000, 0xFFFFFFFF, 0.5), 0xFF808080); // 127.5 → 128
  assert.equal(Core.blendRgb(0xFF000000, 0xFFFFFFFF, -1), 0xFF000000);
  assert.equal(Core.blendRgb(0xFF000000, 0xFFFFFFFF, 2), 0xFFFFFFFF);
  // 深色自定义底 #262A30 → 白 0.92f = 墨色; Kotlin float32 逐通道:
  // r 38*inv+255*t=237.64→238, g 42→237.96→238, b 48→238.44→238 → #EEEEEE
  assert.equal(Core.formatRgbHex(Core.blendRgb(0xFF262A30, 0xFFFFFFFF, 0.92)), '#EEEEEE');
});

test('Core.PRESET_BACKGROUND_HEXES is the Android five-color list in order', () => {
  const { mod } = loadAppearanceModule();
  assert.deepEqual(mod.TodayWidgetAppearanceCore.PRESET_BACKGROUND_HEXES,
    ['#FFF6EC', '#E3EDF7', '#E4EFE4', '#262A30', '#141619']);
  assert.equal(mod.TodayWidgetAppearanceCore.MAX_CUSTOM_COLORS, 12);
});

test('Core.parseCustomColors/serializeCustomColors normalize, dedupe and cap at 12', () => {
  const { mod } = loadAppearanceModule();
  const Core = mod.TodayWidgetAppearanceCore;
  assert.deepEqual(Core.parseCustomColors(null), []);
  assert.deepEqual(Core.parseCustomColors('  '), []);
  assert.deepEqual(Core.parseCustomColors('#aabbcc,#AABBCC,bad,#112233'), ['#AABBCC', '#112233']);
  const many = Array.from({ length: 15 }, (_, i) => `#${(0x100000 + i).toString(16).toUpperCase()}`);
  assert.equal(Core.parseCustomColors(many.join(',')).length, 12); // take(12)
  assert.equal(Core.serializeCustomColors(['#aabbcc', '#AABBCC', '#112233']), '#AABBCC,#112233');
  assert.equal(Core.serializeCustomColors(many).split(',').length, 12);
});

test('Core.addCustomColor dedupes, excludes presets and keeps takeLast(12)', () => {
  const { mod } = loadAppearanceModule();
  const Core = mod.TodayWidgetAppearanceCore;
  assert.deepEqual(Core.addCustomColor([], '#aabbcc'), ['#AABBCC']);
  assert.deepEqual(Core.addCustomColor(['#AABBCC'], '#aabbcc'), ['#AABBCC']); // 去重
  assert.deepEqual(Core.addCustomColor(['#AABBCC'], '#fff6ec'), ['#AABBCC']); // 排除预设
  assert.deepEqual(Core.addCustomColor(['#AABBCC'], 'bad'), ['#AABBCC']);
  const twelve = Array.from({ length: 12 }, (_, i) => `#${(0x100000 + i).toString(16).toUpperCase()}`);
  const added = Core.addCustomColor(twelve, '#ABCDEF');
  assert.equal(added.length, 12);
  assert.equal(added[11], '#ABCDEF');
  assert.equal(added[0], twelve[1]); // takeLast: 挤掉最旧
});

test('Core.removeCustomColor matches ignoring case', () => {
  const { mod } = loadAppearanceModule();
  const Core = mod.TodayWidgetAppearanceCore;
  assert.deepEqual(Core.removeCustomColor(['#AABBCC', '#112233'], '#aabbcc'), ['#112233']);
  assert.deepEqual(Core.removeCustomColor(['#AABBCC'], '#80aabbcc'), []); // normalize 剥 alpha
  assert.deepEqual(Core.removeCustomColor(['#AABBCC'], 'bad'), ['#AABBCC']);
});

// ═══════════ 3. resolveTodayScheme (WidgetBitmapRenderers.kt:87-131) ═══════════

test('resolveTodayScheme: null passthrough; opacity0 minimal ink; theme alpha; custom light/dark blends', () => {
  const { mod, widgetData } = loadAppearanceModule();
  const { TodayWidgetAppearance, resolveTodayScheme } = mod;
  const base = widgetData.resolveSchemePublic('default', false);

  const passthrough = resolveTodayScheme(base, null);
  assert.equal(passthrough.scheme.bg, base.bg);
  assert.equal(passthrough.minimal, false);
  assert.equal(passthrough.courseFillAlpha, null);

  const minimal = resolveTodayScheme(base, new TodayWidgetAppearance(0, true, true, null));
  assert.equal(minimal.minimal, true);
  assert.equal(minimal.courseFillAlpha, 0);
  assert.equal(minimal.courseColorMarker, true);
  assert.equal(minimal.scheme.onSurface, '#FFFFF8EB');
  assert.equal(minimal.scheme.primary, '#FFFFF8EB');
  assert.equal(minimal.scheme.surfaceVariant, '#00000000');
  assert.equal(minimal.scheme.bg.substring(1, 3), '00');

  const half = resolveTodayScheme(base, new TodayWidgetAppearance(50, false, true, null));
  assert.equal(half.minimal, false);
  assert.equal(half.courseFillAlpha, 128);
  assert.equal(half.scheme.bg.substring(1, 3), '80'); // alpha 128 = 0x80
  assert.equal(half.scheme.surfaceVariant.substring(1, 3), '80');
  const opaque = resolveTodayScheme(base, new TodayWidgetAppearance(100, false, true, null));
  assert.equal(opaque.courseFillAlpha, null);
  // alpha 255 → 6 位 hex 与 8 位 #FF 前缀同色 (Android applyAlpha(c,255) 数值不变)
  assert.equal(mod.TodayWidgetAppearanceCore.normalizeHex(opaque.scheme.bg),
    mod.TodayWidgetAppearanceCore.normalizeHex(base.bg));

  const darkCustom = resolveTodayScheme(base, new TodayWidgetAppearance(100, false, true, '#262A30'));
  assert.equal(darkCustom.scheme.isDark, true); // 亮度 < 0.5 翻转
  // alpha 255 → 6 位 hex (Android Color(opaque) 同义, applyAlphaHex >=255 走 formatRgbHex)
  assert.equal(darkCustom.scheme.bg, '#262A30');
  assert.equal(darkCustom.scheme.onSurface, '#EEEEEE'); // blend 0.92f → 白 (float32 逐通道)
  const lightCustom = resolveTodayScheme(base, new TodayWidgetAppearance(100, false, true, '#FFF6EC'));
  assert.equal(lightCustom.scheme.isDark, false);
  assert.equal(lightCustom.scheme.bg, '#FFF6EC');
  // 浅色底 blend → 黑 0.86: 255*0.14=35.7→36=0x24, 246*0.14=34.44→34=0x22, 236*0.14=33.04→33=0x21
  assert.equal(lightCustom.scheme.onSurface, '#242221');
});

test('日列容器底跟随背景透明度, 透明时墨色与容器一致处理', () => {
  const { mod, widgetData } = loadAppearanceModule();
  const { TodayWidgetAppearance, resolveTodayScheme } = mod;
  const base = widgetData.resolveSchemePublic('default', false);

  const clear = resolveTodayScheme(base, new TodayWidgetAppearance(0, false, true, null)).scheme;
  assert.equal(clear.primaryContainer, '#00000000');
  assert.equal(clear.surfaceContainer, '#00000000');
  assert.equal(clear.onPrimaryContainer, '#FFFFF8EB');

  for (const custom of [null, '#262A30']) {
    const half = resolveTodayScheme(base, new TodayWidgetAppearance(50, false, true, custom)).scheme;
    assert.equal(half.primaryContainer.substring(1, 3), '80');
    assert.equal(half.surfaceContainer.substring(1, 3), '80');
  }
});

test('周视图叠透明度时先剥掉原有透明通道', () => {
  const cards = fs.readFileSync(new URL('../../entry/src/main/ets/widgets/WidgetCards.ets', import.meta.url), 'utf8');
  const fn = cards.match(/function withAlphaPrefix\(alpha: string, hex: string\): string \{[\s\S]*?\n\}/)[0];
  const js = fn.replace(/: string/g, '');
  const withAlphaPrefix = new Function(`${js}; return withAlphaPrefix;`)();
  assert.equal(withAlphaPrefix('66', '#FFFFF8EB'), '#66FFF8EB');
  assert.equal(withAlphaPrefix('D1', '#1c1b1f'), '#D11C1B1F');
  assert.match(cards, /return withAlphaPrefix\('D1', this\.schemeOnPrimaryContainer\(\)\);/);
  assert.match(cards, /return withAlphaPrefix\('66', this\.schemeOnSurfaceVariant\(\)\);/);
});

test('courseFillHex/courseBlockBg/courseTextColorFor/markerHeightVp match drawCourse v110', () => {
  const { mod } = loadAppearanceModule();
  // drawCourse: fill = (fillAlpha*greyAlpha+127)/255, greyAlpha=0x99/0xFF
  assert.equal(mod.courseFillHex('#FF6750A4', null, false), '#FF6750A4');
  assert.equal(mod.courseFillHex('#FF6750A4', 128, false), '#806750A4'); // (128*255+127)/255=128
  assert.equal(mod.courseFillHex('#FF6750A4', 128, true), '#4D6750A4'); // (128*153+127)/255=77=0x4D
  assert.equal(mod.courseBlockBg('#FF6750A4', true, 128, false), '#00000000'); // marker → 透明
  assert.equal(mod.courseTextColorFor('#FF6750A4', true, false, false, '#FF1C1B1F'), '#FF1C1B1F');
  assert.equal(mod.courseTextColorFor('#FF6750A4', false, true, false, '#FFFFF8EB'), '#FFFFF8EB');
  assert.equal(mod.courseTextColorFor('#FF6750A4', false, false, false, '#FF1C1B1F'), '#FFFFFF');
  assert.equal(mod.markerHeightVp(30), 19.5); // min(30*0.65, 20)
  assert.equal(mod.markerHeightVp(36), 20);
  assert.equal(mod.separatorHex('#FF1C1B1F', false), '#4D1C1B1F');
  assert.equal(mod.separatorHex('#FF1C1B1F', true), '#261C1B1F');
  assert.equal(mod.columnSeparatorHex('#FF79747E', false), '#2079747E');
  assert.equal(mod.columnSeparatorHex('#FF79747E', true), '#2679747E');
  assert.equal(mod.MINIMAL_SHADOW_RADIUS, 1.25);
  assert.equal(mod.MINIMAL_SHADOW_COLOR, '#80000000');
});

// ═══════════ 4. Store 键名/域 (TodayWidgetAppearance.kt:72-127) ═══════════

test('Store writes Android key names in widget_today_appearance domain; null bg deletes key', () => {
  const { mod, prefs } = loadAppearanceModule();
  const { TodayWidgetAppearance, TodayWidgetAppearanceStore } = mod;
  const ctx = {};
  assert.equal(mod.APPEARANCE_PREFS_NAME, 'widget_today_appearance');
  assert.equal(mod.KEY_CUSTOM_COLORS, 'custom_bg_colors');

  TodayWidgetAppearanceStore.write(ctx, '42', new TodayWidgetAppearance(55, true, false, '#e3edf7'));
  const map = prefs.__map('widget_today_appearance');
  assert.equal(map.get('42'), 55); // opacity 键 = id 字符串本身
  assert.equal(map.get('course_marker_42'), true);
  assert.equal(map.get('remaining_capsule_42'), false);
  assert.equal(map.get('bg_color_42'), '#E3EDF7');

  const readBack = TodayWidgetAppearanceStore.read(ctx, '42');
  assert.equal(readBack.opacity, 55);
  assert.equal(readBack.courseColorMarker, true);
  assert.equal(readBack.showRemainingCourseCapsule, false);
  assert.equal(readBack.backgroundColorHex, '#E3EDF7');

  TodayWidgetAppearanceStore.write(ctx, '42', new TodayWidgetAppearance(100, false, true, null));
  assert.equal(map.has('bg_color_42'), false); // null → remove
  const fresh = TodayWidgetAppearanceStore.read(ctx, '7');
  assert.equal(fresh.opacity, 100);
  assert.equal(fresh.courseColorMarker, false);
  assert.equal(fresh.showRemainingCourseCapsule, true);
  assert.equal(fresh.backgroundColorHex, null);

  // 越界钳制 — Android read/write coerceIn(0,100)
  prefs.__set('widget_today_appearance', '9', 150);
  assert.equal(TodayWidgetAppearanceStore.read(ctx, '9').opacity, 100);

  TodayWidgetAppearanceStore.addCustomColor(ctx, '#AABBCC');
  TodayWidgetAppearanceStore.addCustomColor(ctx, '#112233');
  assert.deepEqual(TodayWidgetAppearanceStore.readCustomColors(ctx), ['#AABBCC', '#112233']);
  assert.equal(map.get('custom_bg_colors'), '#AABBCC,#112233');
  TodayWidgetAppearanceStore.removeCustomColor(ctx, '#aabbcc');
  assert.deepEqual(TodayWidgetAppearanceStore.readCustomColors(ctx), ['#112233']);

  TodayWidgetAppearanceStore.remove(ctx, '42');
  assert.equal(map.has('42'), false);
  assert.equal(map.has('course_marker_42'), false);
  assert.equal(map.has('remaining_capsule_42'), false);
  assert.equal(map.has('bg_color_42'), false);
  assert.equal(map.has('custom_bg_colors'), true); // remove(id) 不动全局色单
});

// ═══════════ 5. bottomBarWideFits / resolveCenterButtonTarget / TwoDay 窗口 ═══════════

test('bottomBarWideFits v110 signature: 20 + capsule(36+4) + buttons(0/132/80) <= wDp', () => {
  const { mod } = loadAppearanceModule();
  const f = mod.bottomBarWideFits;
  assert.equal(f(0, true, true), true); // wDp<=0 保守宽档
  assert.equal(f(60, true, false, true, false), true); // 20+40+0 (无导航)
  assert.equal(f(139, true, true, true, false), false); // 20+40+80=140
  assert.equal(f(140, true, true, true, false), true);
  assert.equal(f(100, true, true, false, false), true); // 胶囊关: 20+0+80=100
  assert.equal(f(191, false, true, true, true), false); // 20+40+132=192
  assert.equal(f(192, false, true, true, true), true);
  assert.equal(f(152, false, true, false, true), true); // 20+0+132=152
  assert.equal(f(100, false, false, true, true), true); // navEnabled=false → buttons 0
});

test('resolveCenterButtonTarget: null→null; current==nearest→today; else nearest', () => {
  const { mod } = loadAppearanceModule();
  const today = new Date(2026, 11, 12);
  const nearest = new Date(2026, 11, 15);
  assert.equal(mod.resolveCenterButtonTarget(today, null, today), null);
  assert.equal(mod.resolveCenterButtonTarget(nearest, nearest, today), today);
  assert.equal(mod.resolveCenterButtonTarget(today, nearest, today), nearest);
});

test('computeTwoDayWindowInputs: showCapsule=false → footerTexts=null (footerH 0); gates match Android', () => {
  const { mod, scheduleData } = loadAppearanceModule();
  const { CourseEntity, DEFAULT_TIME_JSON } = scheduleData;
  const mkCourse = (id, startNode) => {
    const c = new CourseEntity();
    c.id = id; c.courseName = `C${id}`; c.day = 1;
    c.startNode = startNode; c.step = 2; c.startWeek = 1; c.endWeek = 16;
    return c;
  };
  const day = new mod.TwoDayWindowDay();
  day.date = new Date(2026, 11, 12);
  day.isToday = true;
  day.timeJson = DEFAULT_TIME_JSON;
  day.courses = [mkCourse(1, 1), mkCourse(2, 3), mkCourse(3, 5), mkCourse(4, 7),
    mkCourse(5, 9), mkCourse(6, 11), mkCourse(7, 13), mkCourse(8, 15)];
  const other = new mod.TwoDayWindowDay();
  other.date = new Date(2026, 11, 13);
  other.courses = [];
  const footerTextOf = (hidden) => `+${hidden}`;

  const withCapsule = mod.computeTwoDayWindowInputs([day, other], 120, 480, true, false, true, true, footerTextOf);
  assert.ok(withCapsule.visibleByCol !== null);
  assert.ok(withCapsule.footerTexts !== null);
  assert.equal(withCapsule.footerTexts.length, 2);
  assert.ok(withCapsule.visibleByCol[0].length < 8); // 120-44=76vp 预算裁窗
  assert.match(withCapsule.footerTexts[0], /^\+\d+$/);

  const noCapsule = mod.computeTwoDayWindowInputs([day, other], 120, 480, false, false, true, true, footerTextOf);
  assert.equal(noCapsule.footerTexts, null); // footerH=0 且 footerTexts=null
  assert.ok(noCapsule.visibleByCol !== null);
  assert.ok(noCapsule.visibleByCol[0].length >= withCapsule.visibleByCol[0].length); // 多出的 20vp 给内容

  // 闸: forceScroll / 无表 / 学期外 / 全空 → 不开窗
  for (const args of [
    [120, 480, true, true, true, true],
    [120, 480, true, false, false, true],
    [120, 480, true, false, true, false],
  ]) {
    const gated = mod.computeTwoDayWindowInputs([day, other], ...args, footerTextOf);
    assert.equal(gated.visibleByCol, null);
    assert.equal(gated.footerTexts, null);
  }
  const empty = mod.computeTwoDayWindowInputs([other, other], 120, 480, true, false, true, true, footerTextOf);
  assert.equal(empty.visibleByCol, null);
});

// ═══════════ 6. TodayDateNavStore v110 增量 (wseg01) ═══════════

test('hasTodayNavigation only true while anchor==today; selectTodayNav writes selected+anchor', () => {
  const prefs = makePreferences();
  const load = makeLoader(makeNativeStubs(prefs));
  const nav = load('entry/src/main/ets/utils/WidgetDateNavPrefs.ets');
  const ctx = {};
  const today = new Date(2026, 11, 12);
  const yesterday = new Date(2026, 11, 11);
  const target = new Date(2026, 11, 15);
  assert.equal(nav.hasTodayNavigation(ctx, 'f1', today), false);
  nav.selectTodayNav(ctx, 'f1', today, target);
  assert.equal(nav.hasTodayNavigation(ctx, 'f1', today), true);
  // epochDay 载体按 UTC 毫秒往返 (基线实现), 消费端只取年月日 — 按日期分量断言
  const sameDay = (a, b) => a.getFullYear() === b.getFullYear()
    && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
  assert.ok(sameDay(nav.todayNavTarget(ctx, 'f1', today), target));
  // 跨天: 锚点失效
  assert.equal(nav.hasTodayNavigation(ctx, 'f1', new Date(2026, 11, 13)), false);
  assert.ok(sameDay(nav.todayNavTarget(ctx, 'f1', new Date(2026, 11, 13)), new Date(2026, 11, 13)));
  nav.removeTodayNav(ctx, 'f1');
  assert.equal(nav.hasTodayNavigation(ctx, 'f1', today), false);
  assert.ok(yesterday.getTime() < today.getTime());
});

// ═══════════ 7. 编辑页分区顺序不变量 + 预览置顶 ═══════════

test('WidgetEditPage section order: WideGrid < Appearance < Schedule < Alias < Compact < Scroll; preview precedes controls', () => {
  const edit = harmony('entry/src/main/ets/pages/WidgetEditPage.ets');
  const body = edit.slice(edit.indexOf('@Builder\n  Body()'));
  assert.ok(body.length > 0);
  const wideAt = body.indexOf('if (this.isWideGridFamily())');
  const appearanceAt = body.indexOf('if (this.appearanceApplies())');
  const scheduleAt = body.indexOf("widget_edit_section_schedule");
  const aliasAt = body.indexOf("widget_edit_section_alias");
  const compactAt = body.indexOf('if (this.isCompactFamily())');
  const scrollAt = body.indexOf('if (!this.isGridFamily())');
  for (const [name, at] of [['wide', wideAt], ['appearance', appearanceAt], ['schedule', scheduleAt],
    ['alias', aliasAt], ['compact', compactAt], ['scroll', scrollAt]]) {
    assert.ok(at >= 0, `section missing: ${name}`);
  }
  assert.ok(wideAt < appearanceAt, 'WideGrid preview section must precede Appearance');
  assert.ok(appearanceAt < scheduleAt, 'Appearance preview section must precede Schedule controls');
  assert.ok(scheduleAt < aliasAt);
  assert.ok(aliasAt < compactAt);
  assert.ok(compactAt < scrollAt);
  // 外观分区内: 预览图在交互控件之前
  const appearanceSeg = body.slice(appearanceAt, scheduleAt);
  const previewAt = appearanceSeg.indexOf("backgroundColor('#FF30362E')");
  const sliderAt = appearanceSeg.indexOf('widget_background_opacity');
  const swatchAt = appearanceSeg.indexOf('this.DefaultThemeSwatch()');
  assert.ok(previewAt >= 0 && sliderAt >= 0 && swatchAt >= 0);
  assert.ok(previewAt < sliderAt, 'appearance preview must precede opacity slider');
  assert.ok(previewAt < swatchAt, 'appearance preview must precede swatches');
  // 分区标题与预览承载
  assert.match(appearanceSeg, /widget_appearance_section_title/);
  assert.match(appearanceSeg, /TodayWidgetCard\(\{ navButtons: 0 \}\)/);
  assert.match(appearanceSeg, /TwoDayWidgetCard\(\)/);
  assert.match(appearanceSeg, /WeekListWidgetCard\(\)/);
  assert.match(appearanceSeg, /WeekViewWidgetCard\(\)/);
  assert.match(appearanceSeg, /WeekGridWidgetCard\(\)/);
});

test('WidgetEditPage appliesTo covers all 15 variants; standardPreview gates marker/capsule toggles', () => {
  const edit = harmony('entry/src/main/ets/pages/WidgetEditPage.ets');
  assert.match(edit, /private appearanceApplies\(\): boolean \{\s*return widgetVariantByKey\(this\.formName, '2\*2'\)\.key !== '';/);
  assert.match(edit, /private isTwoDayFamily\(\): boolean \{\s*return this\.formName\.startsWith\('TwoDay'\);/);
  assert.match(edit, /private isTodayFamily\(\): boolean \{\s*return this\.formName\.startsWith\('Today'\);/);
  assert.match(edit, /private sharedPreviewFamily\(\): boolean \{\s*return this\.standardPreviewFamily\(\) \|\| this\.isWideGridFamily\(\);/);
  const togglesAt = edit.indexOf('if (this.standardPreviewFamily())');
  const markerAt = edit.indexOf('widget_course_color_marker');
  const capsuleAt = edit.indexOf('widget_show_remaining_course_capsule');
  const resetAt = edit.indexOf('widget_reset_appearance');
  assert.ok(togglesAt >= 0 && markerAt > togglesAt && capsuleAt > togglesAt);
  assert.ok(resetAt > capsuleAt, 'reset row is last in the appearance group');
  // 恢复默认: opacity=100 + new TodayWidgetAppearance()
  assert.match(edit, /private resetAppearance\(\): void \{\s*this\.opacitySlider = 100;\s*this\.setAppearance\(new TodayWidgetAppearance\(\)\);/);
  // 幽灵基线独立采样一次 (进页 Store.read), epsilon 0.5
  assert.match(edit, /this\.opacityBaseline = TodayWidgetAppearanceStore\.read\(pageContext, this\.formId\)\.opacity;/);
  assert.match(edit, /Math\.abs\(this\.opacitySlider - this\.opacityBaseline\) > 0\.5/);
});

test('WidgetEditPage three setters copy WidgetEditViewModel v110 semantics', () => {
  const edit = harmony('entry/src/main/ets/pages/WidgetEditPage.ets');
  // setAppearance: Store.write → state → refreshAll
  const setSeg = edit.slice(edit.indexOf('private async setAppearance('), edit.indexOf('private async addCustomBackgroundColor('));
  assert.match(setSeg, /TodayWidgetAppearanceStore\.write\(getContext\(this\), this\.formId, next\);/);
  assert.match(setSeg, /this\.appearance = next;/);
  assert.match(setSeg, /await this\.refreshPlacedWidgets\(\);/);
  assert.match(edit, /private async refreshPlacedWidgets\(\)[\s\S]*?try \{\s*await WidgetUpdater\.refreshAll\(\);/);
  // addCustomBackgroundColor: normalize 非法 return; opacity==0→85; 选中该色
  const addSeg = edit.slice(edit.indexOf('private async addCustomBackgroundColor('), edit.indexOf('private async removeCustomBackgroundColor('));
  assert.match(addSeg, /const normalized: string \| null = TodayWidgetAppearanceCore\.normalizeHex\(hex\);\s*if \(normalized === null\) \{ return; \}/);
  assert.match(addSeg, /TodayWidgetAppearanceStore\.addCustomColor\(getContext\(this\), normalized\)/);
  assert.match(addSeg, /current\.opacity === 0 \? 85 : current\.opacity/);
  assert.match(addSeg, /current\.courseColorMarker, current\.showRemainingCourseCapsule, normalized\)/);
  assert.match(addSeg, /TodayWidgetAppearanceStore\.write\(getContext\(this\), this\.formId, next\);/);
  assert.match(addSeg, /this\.customBackgroundColors = updated;/);
  // removeCustomBackgroundColor: 当前底色==被删色(忽略大小写) → null 并落库; 否则不动外观
  const rmSeg = edit.slice(edit.indexOf('private async removeCustomBackgroundColor('), edit.indexOf('private onOpacitySlide('));
  assert.match(rmSeg, /TodayWidgetAppearanceStore\.removeCustomColor\(getContext\(this\), normalized\)/);
  assert.match(rmSeg, /current\.backgroundColorHex\.toUpperCase\(\) === normalized\.toUpperCase\(\)/);
  assert.match(rmSeg, /current\.showRemainingCourseCapsule, null\);/);
  assert.match(rmSeg, /TodayWidgetAppearanceStore\.write\(getContext\(this\), this\.formId, next\);/);
  // 色板点击 opacity==0→85 (AppearanceSection ColorSwatchCircle onClick)
  assert.match(edit, /private selectBackgroundColor\(hex: string\): void \{\s*const nextOpacity: number = this\.appearance\.opacity === 0 \? 85 : this\.appearance\.opacity;/);
  // 滑条 round+钳 0..100, 变化才落库
  assert.match(edit, /const rounded: number = Math\.min\(Math\.max\(Math\.round\(value\), 0\), 100\);/);
  assert.match(edit, /if \(rounded !== this\.appearance\.opacity\)/);
});

test('WidgetEditPage WideGrid observe keeps frames on non-ready snapshots and hides message with frames', () => {
  const edit = harmony('entry/src/main/ets/pages/WidgetEditPage.ets');
  // liveAppearance 入参 (WeekGridWidePreviewLoader.load(liveAppearance))
  assert.match(edit, /WidgetWidePreview\.load\(getContext\(this\), this\.formId, this\.wideMode\(\), this\.labelSideRight, this\.appearance\)/);
  // frames 守卫: 非 READY 且已有帧 → 只更新状态
  assert.match(edit, /if \(snapshot\.status !== WIDE_PREVIEW_READY && this\.widePreviewHasFrame\) \{\s*this\.widePreviewStatus = snapshot\.status;\s*return;\s*\}/);
  assert.match(edit, /this\.widePreviewHasFrame = snapshot\.status === WIDE_PREVIEW_READY;/);
  // message?.takeIf { frames.isEmpty() }
  assert.match(edit, /if \(this\.widePreviewStatus !== WIDE_PREVIEW_READY && !this\.widePreviewHasFrame\)/);
  // 有旧帧时卡片保留渲染
  assert.match(edit, /if \(this\.widePreviewStatus === WIDE_PREVIEW_READY \|\| this\.widePreviewHasFrame\)/);
  // setAppearance 后宽档预览也刷新 (LaunchedEffect scope.appearance)
  const setSeg = edit.slice(edit.indexOf('private async setAppearance('), edit.indexOf('private async addCustomBackgroundColor('));
  assert.match(setSeg, /this\.refreshWidePreview\(\);/);
});

test('appearance preview refresh uses live appearance and observes the appearance prefs domain', () => {
  const edit = harmony('entry/src/main/ets/pages/WidgetEditPage.ets');
  assert.match(edit, /preferences\.getPreferencesSync\(context, \{ name: APPEARANCE_PREFS_NAME \}\)/);
  assert.match(edit, /this\.appearancePrefs\.on\('change', this\.appearancePrefListener\)/);
  assert.match(edit, /this\.appearancePrefs\.off\('change', this\.appearancePrefListener\)/);
  const refreshSeg = edit.slice(edit.indexOf('private refreshAppearancePreview()'), edit.indexOf('private async setAppearance('));
  assert.match(refreshSeg, /loadTwoDayPreview\(getContext\(this\), this\.formId, live, this\.scrollEnabled\)/);
  assert.match(refreshSeg, /loadTodayPreview\(getContext\(this\), this\.formId, live\)/);
  assert.match(refreshSeg, /loadOtherPreview\(getContext\(this\), this\.formId, this\.formName, live\)/);
  assert.match(refreshSeg, /this\.opacitySlider, this\.appearance\.courseColorMarker/);
  // 取色器: 标题键 + 确认走 addCustomBackgroundColor
  assert.match(edit, /widget_background_color_custom/);
  assert.match(edit, /private confirmPicker\(\): void \{[\s\S]*?this\.addCustomBackgroundColor\(picked\);/);
  // 色板序列 = (PRESET + custom).distinct()
  assert.match(edit, /TodayWidgetAppearanceCore\.PRESET_BACKGROUND_HEXES\.concat\(this\.customBackgroundColors\)/);
});

// ═══════════ 8. 渲染层 v110 增量 ═══════════

test('Today/TwoDay cards carry appearance payload props and v110 render branches', () => {
  const cards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
  const todaySeg = cards.slice(cards.indexOf('export struct TodayWidgetCard'), cards.indexOf('export struct WeekListWidgetCard'));
  const twoDaySeg = cards.slice(cards.indexOf('export struct TwoDayWidgetCard'), cards.indexOf('export struct WeekGridWideWidgetCard'));
  for (const seg of [todaySeg, twoDaySeg]) {
    assert.match(seg, /@LocalStorageProp\('courseMarker'\) courseMarker: number = 0/);
    assert.match(seg, /@LocalStorageProp\('minimal'\) minimal: number = 0/);
    assert.match(seg, /@LocalStorageProp\('courseFillAlpha'\) courseFillAlpha: number = -1/);
    assert.match(seg, /@LocalStorageProp\('showCapsule'\) showCapsule: number = 1/);
    assert.match(seg, /MINIMAL_SHADOW_RADIUS/);
    assert.match(seg, /courseBlockBg\(course\.bgColor/);
    // 栏间竖分隔线 — Android sepColor (Today:534-547 / TwoDay:1520-1530)
    assert.match(seg, /separatorHex\(/);
  }
  // 中钮条件 isToday==0 || hasNearestBusy==1 (TodayWidget.kt configureTodayBar)
  assert.match(todaySeg, /@LocalStorageProp\('hasNearestBusy'\) hasNearestBusy: number = 0/);
  assert.match(todaySeg, /if \(this\.isToday === 0 \|\| this\.hasNearestBusy === 1\)/);
  assert.match(todaySeg, /bottomBarWideFits\(this\.barW, this\.isToday === 1, this\.navButtons === 1,\s*this\.showCapsule === 1, this\.isToday === 0 \|\| this\.hasNearestBusy === 1\)/);
  // 胶囊闸
  assert.match(todaySeg, /if \(this\.showCapsule === 1\)/);
  assert.match(twoDaySeg, /this\.windowsActive\(\) && this\.showCapsule === 1/);
  // 字号: Today 单课行 13 / 栏内 10; TwoDay 10 / 9 (meta = name-2)
  assert.match(todaySeg, /private rowNameFontNum\(\): number \{[\s\S]*?return 10;[\s\S]*?return 13;/);
  assert.match(twoDaySeg, /private twoDayNameFontNum\(\): number \{[\s\S]*?return 9;[\s\S]*?return 10;/);
  // TwoDay 列分隔线 onSurfaceVariant 0x20/0x26
  assert.match(twoDaySeg, /columnSeparatorHex\(this\.schemeOnSurfaceVariant\(\), this\.minimal === 1\)/);
});

test('WeekList capsules keep renderWeekListRegular 153/255 semantics without marker/fillAlpha/minimal', () => {
  const cards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
  const listSeg = cards.slice(cards.indexOf('export struct WeekListWidgetCard'), cards.indexOf('export struct WeekViewWidgetCard'));
  assert.match(listSeg, /textColorOnHex\(course\.bgColor, this\.schemeIsDark\(\), this\.schemeOnSurface\(\)\)/);
  assert.match(listSeg, /withAlpha\(course\.bgColor, course\.grey === 1 \? 153 \/ 255 : 1\)/);
  assert.doesNotMatch(listSeg, /this\.courseMarker/);
  assert.doesNotMatch(listSeg, /this\.minimal/);
  assert.doesNotMatch(listSeg, /this\.courseFillAlpha/);
  assert.doesNotMatch(listSeg, /courseBlockBg/);
});

test('WeekGrid course alpha stays 200/120 baseline; wide card keeps colorless 153/255 + 220/120', () => {
  const cards = harmony('entry/src/main/ets/widgets/WidgetCards.ets');
  const gridSeg = cards.slice(cards.indexOf('export struct WeekGridWidgetCard'), cards.indexOf('export struct TwoDayWidgetCard'));
  assert.match(gridSeg, /private gridCardAlpha\(grey: number\): number \{\s*return \(grey === 1 \? 120 : 200\) \/ 255;\s*\}/);
  assert.doesNotMatch(gridSeg, /fillAlphaFromPayload\(this\.courseFillAlpha\)/);
  // appearanceScheme 只换 bg (bgSurface/bgContainer 都取 appearanceScheme.bg)
  assert.match(gridSeg, /private schemeBg\(\): string \{ return this\.parseScheme\(\)\['bg'\] \|\| this\.parseScheme\(\)\['surfaceContainer'\]/);
  const wideSeg = cards.slice(cards.indexOf('export struct WeekGridWideWidgetCard'));
  assert.match(wideSeg, /if \(this\.colorless === 1\) \{ return grey === 1 \? 153 \/ 255 : 1\.0; \}/);
  assert.match(wideSeg, /return grey === 1 \? 120 \/ 255 : 220 \/ 255;/);
});

test('ScheduleWidget publishes appearance payload, toggles nearest-busy day and removes store on delete', () => {
  const sw = harmony('entry/src/main/ets/widgets/WidgetPublisher.ets');
  assert.match(sw, /appearancePayloadFields/);
  assert.match(harmony('entry/src/main/ets/widgets/ScheduleWidget.ets'), /TodayWidgetAppearanceStore\.remove\(this\.context, formId\)/);
  assert.match(sw, /private async toggleNearestBusyDay\(formId: string\)/);
  assert.match(sw, /await this\.toggleNearestBusyDay\(formId\)/);
  assert.match(sw, /payload\.hasNearestBusy = await this\.nearestBusyTargetFor\(/);
  assert.match(sw, /resolveCenterButtonTarget/);
});

test('WidgetWidePreview.load accepts liveAppearance with Store.read fallback', () => {
  const wide = harmony('entry/src/main/ets/widgets/WidgetWidePreview.ets');
  assert.match(wide, /liveAppearance: TodayWidgetAppearance \| null = null/);
  assert.match(wide, /liveAppearance !== null\s*\? liveAppearance : TodayWidgetAppearanceStore\.read\(context, formId\)/);
});

test('WidgetAppearancePreview geometry and sample courses match Android WidgetAppearancePreview.kt', () => {
  const preview = harmony('entry/src/main/ets/widgets/WidgetAppearancePreview.ets');
  assert.match(preview, /APPEARANCE_PREVIEW_W_DP: number = 280/);
  assert.match(preview, /APPEARANCE_PREVIEW_H_DP: number = 120/);
  assert.match(preview, /APPEARANCE_PREVIEW_WEEK_H_DP: number = 160/);
  assert.match(preview, /APPEARANCE_PREVIEW_GRID_H_DP: number = 250/);
  assert.match(preview, /APPEARANCE_PREVIEW_SMALL_DP: number = 160/);
  assert.match(preview, /math\.color = '#FF6750A4'/);
  assert.match(preview, /english\.color = '#FF3D8BCD'/);
  assert.match(preview, /widget_preview_sample_math/);
  assert.match(preview, /widget_preview_sample_english_room/);
  // 宽档族返 null — 预览由 WideGrid 分区承载
  assert.match(preview, /if \(formName === 'WeekGridWideWidgetCard' \|\| formName === 'WeekGridWideHWidgetCard'\) \{\s*return null;/);
});

// ═══════════ 9. 14 新键 × 6 语言 (值 = AAPT2 解码真值) ═══════════

const NEW_KEYS = [
  'widget_background_opacity', 'widget_reset_appearance', 'widget_course_color_marker',
  'widget_preview_sample_math', 'widget_preview_sample_english', 'widget_preview_sample_math_room',
  'widget_preview_sample_english_room', 'widget_show_remaining_course_capsule',
  'widget_appearance_section_title', 'widget_background_color', 'widget_background_color_default',
  'widget_background_color_custom', 'widget_add_custom_color', 'widget_remove_custom_color',
];
const LOCALES = ['base', 'zh_CN', 'zh_TW', 'en_US', 'es_ES', 'ja_JP'];

test('14 v1.1.0 widget appearance keys exist in all 6 locales', () => {
  for (const locale of LOCALES) {
    const table = new Map(JSON.parse(harmony(`entry/src/main/resources/${locale}/element/string.json`))
      .string.map((x) => [x.name, x.value]));
    for (const key of NEW_KEYS) {
      assert.ok(table.has(key), `${key} missing in ${locale}`);
    }
  }
});

test('14 key values equal the AAPT2-decoded Android truth when delta file is available', () => {
  const deltaPath = '/tmp/parity/v110-strings-delta.json';
  if (!fs.existsSync(deltaPath)) {
    // 真值文件不在本机时退化为存在性断言 (上一测试已覆盖), 明确跳过值比对
    return;
  }
  const delta = JSON.parse(fs.readFileSync(deltaPath, 'utf8'));
  for (const locale of LOCALES) {
    const table = new Map(JSON.parse(harmony(`entry/src/main/resources/${locale}/element/string.json`))
      .string.map((x) => [x.name, x.value]));
    const truth = delta[locale]?.new ?? {};
    for (const key of NEW_KEYS) {
      assert.equal(table.get(key), truth[key], `${key} value drift in ${locale}`);
    }
  }
});

// ═══════════ 10. 红验证: HEAD 快照必须缺全部 v110 外观面 ═══════════

test('red check: HEAD snapshot lacks the appearance module, keys, sections and render branches', () => {
  if (!process.env.SLEEPY_APPEARANCE_HEAD_ROOT) { return; }
  const headRoot = process.env.SLEEPY_APPEARANCE_HEAD_ROOT.replace(/\/$/, '');
  const headRead = (p) => fs.readFileSync(path.join(headRoot, p), 'utf8');
  const headExists = (p) => fs.existsSync(path.join(headRoot, p));
  const failures = [];
  const expect = (label, fn) => {
    try { fn(); } catch (e) { failures.push(label); }
  };
  expect('TodayWidgetAppearance.ets absent', () => {
    assert.ok(headExists('entry/src/main/ets/widgets/TodayWidgetAppearance.ets'));
  });
  expect('edit page appearance section', () => {
    assert.match(headRead('entry/src/main/ets/pages/WidgetEditPage.ets'), /widget_appearance_section_title/);
  });
  expect('edit page addCustomBackgroundColor', () => {
    assert.match(headRead('entry/src/main/ets/pages/WidgetEditPage.ets'), /addCustomBackgroundColor/);
  });
  expect('cards courseMarker prop', () => {
    assert.match(headRead('entry/src/main/ets/widgets/WidgetCards.ets'), /@LocalStorageProp\('courseMarker'\)/);
  });
  expect('ScheduleWidget toggleNearestBusyDay', () => {
    assert.match(headRead('entry/src/main/ets/widgets/WidgetPublisher.ets'), /toggleNearestBusyDay/);
  });
  expect('nav selectTodayNav', () => {
    assert.match(headRead('entry/src/main/ets/utils/WidgetDateNavPrefs.ets'), /selectTodayNav/);
  });
  expect('base locale 14 keys', () => {
    const table = new Map(JSON.parse(headRead('entry/src/main/resources/base/element/string.json'))
      .string.map((x) => [x.name, x.value]));
    for (const key of NEW_KEYS) { assert.ok(table.has(key), key); }
  });
  // HEAD 必须全红 (每个 v110 断言都失败), 否则红绿验证失真
  assert.equal(failures.length, 7, `HEAD unexpectedly passes: ${failures.join(', ')}`);
});

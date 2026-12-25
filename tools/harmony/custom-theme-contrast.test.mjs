// 自定义配色: 主色系当文字用时在各色相下都要看得清。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const ts = require('typescript');
const ETS = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../entry/src/main/ets');

function load(rel) {
  const compiled = ts.transpileModule(fs.readFileSync(path.join(ETS, `${rel}.ets`), 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports){${compiled}\n})`)((specifier) => {
    if (specifier.startsWith('../theme/')) return load(specifier.slice(3));
    return {};
  }, module, module.exports);
  return module.exports;
}

function luminance(color) {
  const [r, g, b] = [-6, -4, -2].map((at) => {
    const c = parseInt(color.slice(at, at + 2 || undefined), 16) / 255;
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function ratio(a, b) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

test('任意色相下主色系与底色和其上文字的对比度不低于 4.5', () => {
  const { deriveCustomScheme, hsvToHex } = load('utils/CustomTheme');
  for (let hue = 0; hue < 360; hue += 15) {
    const seed = hsvToHex(hue, 0.6, 0.7);
    for (const isDark of [false, true]) {
      const s = deriveCustomScheme({ primary: seed, secondary: seed, tertiary: seed,
        surfaceHue: 265, surfaceChroma: 8 }, isDark);
      for (const role of ['primary', 'secondary', 'tertiary']) {
        const on = `on${role[0].toUpperCase()}${role.slice(1)}`;
        for (const [fg, bg] of [[s[role], s.surface], [s[role], s.surfaceContainerHigh], [s[on], s[role]]]) {
          assert.ok(ratio(fg, bg) >= 4.5, `色相 ${hue} 深色 ${isDark} ${role}: ${fg} / ${bg}`);
        }
      }
    }
  }
});

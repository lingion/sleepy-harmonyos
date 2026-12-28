// 网格卡片两段文字(课程名/副信息)的几何 — 对齐 Android ui/component/GridCardText.kt 的
// GridCardTextLayout object (932c0c43c/#576)。
// Android 真源: app/src/test/java/com/lingion/sleepy/ui/component/GridCardTextLayoutTest.kt (v1.1.3)。
// 用真实 TypeScript 编译执行 GridCardTextLayout.ets (纯逻辑无 import, 无需剥类型标注)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../package.json', import.meta.url));
const ts = require('typescript');
const ROOT = new URL('../../', import.meta.url).pathname.replace(/\/$/, '');
const FILE = path.join(ROOT, 'entry/src/main/ets/utils/GridCardTextLayout.ets');

function load() {
  const js = ts.transpileModule(fs.readFileSync(FILE, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
  }).outputText;
  const module = { exports: {} };
  vm.runInThisContext(`(function(module, exports) {${js}\n})`, { filename: FILE })(module, module.exports);
  return module.exports;
}

const steps = (() => { const out = []; for (let i = 0; i <= 20; i++) out.push(i / 20); return out; })();

test('默认值复现引入设置前的固定布局: 课程名在副信息以上空间居中, 副信息贴底', () => {
  const G = load();
  const nameY = 0.5, subY = 1;
  const t = G.tops(100, 26, 22, nameY, subY);
  assert.equal(t.name, 26);
  assert.equal(t.sub, 78);
  assert.equal(G.subMaxHeight(100, 2, 13, 11), 100);
  assert.equal(G.align(nameY), 'center');
  assert.equal(G.left(60, 40, 3, 30, nameY), 10);
});

test('任意位置取值下两段文字都不重叠、不出界, 位置更靠上的一段在上', () => {
  const G = load();
  for (const nameY of steps) {
    for (const subY of steps) {
      for (const [nameH, subH] of [[26, 22], [13, 11], [60, 40]]) {
        const t = G.tops(100, nameH, subH, nameY, subY);
        const at = `nameY=${nameY} subY=${subY}`;
        if (subY >= nameY) {
          assert.ok(t.name + nameH <= t.sub, at);
        } else {
          assert.ok(t.sub + subH <= t.name, at);
        }
        assert.ok(t.name >= 0 && t.name + nameH <= 100, at);
        assert.ok(t.sub >= 0 && t.sub + subH <= 100, at);
      }
    }
  }
});

test('副信息行数调大后仍给课程名留一行, 矮卡片保住两行副信息的原有保证', () => {
  const G = load();
  assert.equal(G.subMaxHeight(60, 6, 13, 11), 47);
  assert.equal(G.subMaxHeight(30, 6, 13, 11), 22);
  assert.equal(G.subMaxHeight(15, 6, 13, 11), 15);
});

test('水平位置把笔画从一侧移到另一侧, 随 x 单调变化', () => {
  const G = load();
  const inkLeft = (x) => G.left(60, 60, 10, 50, x) + 10;
  assert.equal(inkLeft(0), 0);
  assert.equal(inkLeft(1), 20);
  const positions = steps.map(inkLeft);
  const sorted = [...positions].sort((a, b) => a - b);
  assert.deepEqual(positions, sorted);
  assert.equal(G.align(0), 'left');
  assert.equal(G.align(1), 'right');
});

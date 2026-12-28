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

// resolveMeasuredHeights: 修复"把 nameLines(最多能放几行的上限)当成实际行数" 的缺陷
// (GridCardTextView.ets 原先用 nameLines * 13 * nameScale 当课程名高度; nameLines 是调用方传入的
// 上限 linesThatFit, 不是真实行数, 高卡片里一行的课程名会被按上限算出虚高, 剩余高度归零,
// 课程名从居中跳到卡片顶端)。本组测试直接喂"真实测量得到的高度", 而不是行数估算。
test('高卡片+默认设置+一行课程名: 课程名高度等于测量值(不是行数上限), 在副信息上方的剩余空间居中', () => {
  const G = load();
  const height = 200;
  const measuredNameH = 13; // 真实测量: 只有一行
  const measuredSubH = 11; // 真实测量: 副信息一行
  const h = G.resolveMeasuredHeights(height, measuredNameH, measuredSubH, true, 2, 13, 11);
  // 旧公式会算成 nameLines(上限, 默认 6) * 13 = 78, 本测试锁住正确值 13
  assert.equal(h.name, 13);
  assert.equal(h.sub, 11);
  const t = G.tops(height, h.name, h.sub, 0.5, 1);
  // 副信息贴底 (subY=1), 课程名在副信息以上的剩余空间里居中 (nameY=0.5)
  assert.equal(t.sub, height - measuredSubH);
  assert.equal(t.name, Math.round((t.sub - measuredNameH) * 0.5));
});

test('两行课程名: 高度跟着测量值变成两倍, 居中位置相应下移', () => {
  const G = load();
  const height = 200;
  const measuredNameH = 26; // 真实测量: 两行
  const measuredSubH = 11;
  const h = G.resolveMeasuredHeights(height, measuredNameH, measuredSubH, true, 2, 13, 11);
  assert.equal(h.name, 26);
  assert.equal(h.sub, 11);
  const t = G.tops(height, h.name, h.sub, 0.5, 1);
  assert.equal(t.name, Math.round((height - measuredSubH - measuredNameH) * 0.5));
});

test('无副信息: 副信息高度强制为 0, 课程名用整卡高度收口测量值', () => {
  const G = load();
  const height = 200;
  const measuredNameH = 13;
  const h = G.resolveMeasuredHeights(height, measuredNameH, /* measuredSubHeight 应被忽略 */ 999, false, 2, 13, 11);
  assert.equal(h.sub, 0);
  assert.equal(h.name, 13);
});

test('课程名放不下: 测量高度超过剩余空间时收口到剩余空间, 不会把副信息挤出卡片', () => {
  const G = load();
  const height = 20;
  const measuredSubH = 11; // 一行副信息吃掉 11
  const measuredNameH = 26; // 两行课程名量出来要 26, 但只剩 9
  const h = G.resolveMeasuredHeights(height, measuredNameH, measuredSubH, true, 2, 13, 11);
  assert.equal(h.sub, 11);
  assert.equal(h.name, height - measuredSubH); // 收口到剩余的 9, 不是测量值 26
  const t = G.tops(height, h.name, h.sub, 0.5, 1);
  assert.ok(t.name >= 0 && t.name + h.name <= height);
  assert.ok(t.sub >= 0 && t.sub + h.sub <= height);
});

// clampedMaxLines: 喂给 measureTextSize/Text.maxLines 的行数上限必须按高度收口, 不能直接用
// 设置值——矮卡片里课程名设置成 6 行时, 不收口会真的画出 6 行, 压住副信息并超出卡片边界。
test('clampedMaxLines: 可用高度放得下设置值时原样返回, 放不下时按行高收口到能放下的行数', () => {
  const G = load();
  // 200 高、行高 13, 能放 15 行, 远超设置值 6, 原样返回设置值
  assert.equal(G.clampedMaxLines(6, 200, 13), 6);
  // 只有 40 高, 行高 13, 能放 3 行(floor(40/13)=3), 比设置值 6 小, 收口到 3
  assert.equal(G.clampedMaxLines(6, 40, 13), 3);
  // 可用高度比一行还矮时至少给 1 行, 不会收口到 0
  assert.equal(G.clampedMaxLines(6, 5, 13), 1);
});

test('矮卡片 + 很长的课程名设置 6 行上限: 收口后两段顶边加高度既不重叠也不超出卡片', () => {
  const G = load();
  const height = 40; // 矮卡片
  const nameLineH = 13;
  const subLineH = 11;
  const subSettingLines = 2;
  const nameSettingLines = 6; // 用户把课程名行数上限拖到很大
  // 先量副信息: 可用高度 = subMaxHeight, 行数上限按它收口
  const subAvail = G.subMaxHeight(height, subSettingLines, nameLineH, subLineH);
  const clampedSubLines = G.clampedMaxLines(subSettingLines, subAvail, subLineH);
  // 假设副信息很长, 真的量满收口后的行数上限
  const measuredSubH = clampedSubLines * subLineH;
  // 再用剩余高度给课程名收口: 剩余高度 = 整卡高度 - 副信息实际高度
  const nameAvail = Math.max(height - Math.min(measuredSubH, subAvail), 0);
  const clampedNameLines = G.clampedMaxLines(nameSettingLines, nameAvail, nameLineH);
  assert.ok(clampedNameLines < nameSettingLines, '矮卡片必须把 6 行收口到更少, 不能真的量出 6 行');
  // 假设课程名很长, 真的量满收口后的行数上限(即最坏情形: 测量值顶满收口后的上限)
  const measuredNameH = clampedNameLines * nameLineH;
  const h = G.resolveMeasuredHeights(height, measuredNameH, measuredSubH, true, subSettingLines, nameLineH, subLineH);
  const t = G.tops(height, h.name, h.sub, 0.5, 1);
  // 两段顶边加高度都不越界, 且课程名顶边加高度不超过副信息顶边(不重叠)
  assert.ok(t.name >= 0 && t.name + h.name <= height, '课程名不超出卡片');
  assert.ok(t.sub >= 0 && t.sub + h.sub <= height, '副信息不超出卡片');
  assert.ok(t.name + h.name <= t.sub + 1e-9, '课程名不会压住副信息(顶边+高度不超过副信息顶边)');
});

test('高卡片 + 一行课程名: 收口不改变已有行为, 仍在副信息上方居中', () => {
  const G = load();
  const height = 200; // 高卡片
  const nameLineH = 13;
  const subLineH = 11;
  const nameSettingLines = 6;
  const subSettingLines = 2;
  const subAvail = G.subMaxHeight(height, subSettingLines, nameLineH, subLineH);
  const clampedSubLines = G.clampedMaxLines(subSettingLines, subAvail, subLineH);
  const measuredSubH = subLineH; // 真实测量: 副信息其实只有一行
  const nameAvail = Math.max(height - Math.min(measuredSubH, subAvail), 0);
  const clampedNameLines = G.clampedMaxLines(nameSettingLines, nameAvail, nameLineH);
  // 高卡片放得下设置值, 收口不应该把上限缩小
  assert.equal(clampedSubLines, subSettingLines);
  assert.equal(clampedNameLines, nameSettingLines);
  const measuredNameH = nameLineH; // 真实测量: 课程名其实只有一行
  const h = G.resolveMeasuredHeights(height, measuredNameH, measuredSubH, true, subSettingLines, nameLineH, subLineH);
  const t = G.tops(height, h.name, h.sub, 0.5, 1);
  assert.equal(t.sub, height - measuredSubH);
  assert.equal(t.name, Math.round((t.sub - measuredNameH) * 0.5));
});
